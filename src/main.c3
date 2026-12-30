module asinter;

import libc;
import std::io;
import std::os::posix;

const int PTRACE_GETREGS = 12;
const int PTRACE_SETREGS = 13;
const int PTRACE_CONT = 7;
const int REG_BYTES = 64 / 8; // 64 bit

excuse INVALID_WAITPID_STATUS;
fn void? verifyWaitpidStoppedStatus(CInt received, CInt expected) {
    if (!posix::wIFSTOPPED(received)) {
        io::printn("waitpid failed: status is not STOPPED");
        return INVALID_WAITPID_STATUS~;
    }

    if (posix::wSTOPSIG(received) != expected) {
        io::printfn("waitpid failed: signal is not the expected one: %d", expected);
        return INVALID_WAITPID_STATUS~;
    }
}

excuse OP_TOO_LONG;
fn void? processAssembly(String src, SubProcess* subProcess) => @pool() {
    io::printfn("Assembling:\n%s", src);
    char[]? bytes = assemble(tmem, src, org: (ulong)subProcess.code);
    if (catch err = bytes) {
        io::printfn("Failed to assemble source | %s", err);
        return ASSEMBLY_FAILED~;
    }

    if (bytes.len >= subProcess.codeSize) {
        io::printfn("Operation is too long | %s", toHex(tmem, bytes));
        return OP_TOO_LONG~;
    }

    libc::memcpy(subProcess.code, bytes.ptr, bytes.len * char::size);
    libc::memset(subProcess.code + bytes.len * char::size, 0xCC, 1);

    subProcess.regs.rip = (ulong)subProcess.code;
    subProcess.setRegs()!;
    subProcess.cont()!;

    CInt? instructionStatus = subProcess.waitpid();
    if (catch err = instructionStatus) {
        io::printn("waitpid returned an error");
        return err~;
    }

    verifyWaitpidStoppedStatus(instructionStatus, libc::SIGTRAP)!;
    subProcess.loadRegs()!;
}

fn String buildSourceWithVariables(Allocator allocator, SubProcess* subProcess, String source) => @pool() {
    DString builder;
    builder.init(tmem);
    subProcess.vars.@each(; key, value) {
        String append = string::format(tmem, "%s equ %s\n", key, value.value);
        builder.append(append);
    };
    builder.append(source);
    return builder.copy_str(allocator);
}

fn int main(String[] args) {
    // Create and start sub process that automatically stops
    SubProcess subProcess;
    if (catch subProcess.init()) return 1;
    if (catch subProcess.start()) return 1;
    defer subProcess.deinit();

    // Wait for the subprocess to return a stop status
    CInt? waitStatus = subProcess.waitpid();
    if (catch err = waitStatus) {
        io::printfn("waitpid returned an error | %s", err);
        return 1;
    }

    if (catch verifyWaitpidStoppedStatus(waitStatus, libc::SIGSTOP)) return 1;

    // Set PTRACE_O_EXITKILL so when the main process exits, the subprocess doesn't hang
    CLong pTraceResult = ptrace(0x4200, subProcess.pid, null, (void*)0x100000);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_SETOPTIONS:PTRACE_O_EXITKILL");
        return 1;
    }

    // Initialize subprocess' registers
    if (catch subProcess.loadRegs()) return 1;
    subProcess.regs.zeroGeneralPurpose();
    subProcess.regs.rsp = (ulong)subProcess.stack + subProcess.stackSize;
    subProcess.regs.origRax = (ulong)-1;
    if (catch subProcess.setRegs()) return 1;

    io::printn("Welcome to asinter. Start typing assembly to run it:");
    while MAIN: (true) {
        io::print("|> ");
        @pool() {
            String? line = io::readline(tmem);
            if (catch err = line) {
                io::printfn("Failed to read line | %s", err);
                break;
            }

            line = line.trim();
            if (line.len < 1) continue MAIN;
            if (checkBuiltIn(line, &subProcess)) continue MAIN;

            String source = buildSourceWithVariables(tmem, &subProcess, line);
            if (catch err = processAssembly(source, &subProcess)) {
                switch (err) {
                    case OP_TOO_LONG:     nextcase;
                    case ASSEMBLY_FAILED: continue MAIN;
                    default:              return 1;
                }
            }
        };
    }
    return 0;
}

fn bool checkBuiltIn(String line, SubProcess* proc) => @pool() {
    String[] split = line.split(tmem, " ", skip_empty: true);
    if (split.len == 0 || split[0].trim().len == 0) return false;

    String key = split[0].trim();
    if (key[0] != '.') return false;
    key = key.trim_left(".");

    bool toReturn = false;
    switch (key) {
        case "getReg":
            toReturn = true;
            if (split.len < 2) {
                io::printn("Please provide a reg name");
                break;
            }

            if (split.len > 2) {
                io::printn("Too many arguments provided");
                break;
            }
            printReg(&proc.regs, split[1].trim());
        case "printVars":
            toReturn = true;
            if (split.len > 1) {
                io::printn("printVars does not take any parameters");
                break;
            }

            if (proc.vars.len() < 1) {
                io::printn("No variables set");
                break;
            }

            proc.vars.@each(; keyVal, value) {
                if (value.type == STRING) {
                    io::printfn("STRING %s at 0x%x:\t%s", keyVal, value.value, (ZString)value.value);
                } else {
                    io::printfn("%s %s:\t0x%x", value.type, keyVal, value.value);
                }
            };
        case "int":
            toReturn = true;
            String[] stringSplit = line.trim().split(tmem, " ", 3, true);
            if (stringSplit.len != 3) {
                io::printn("Invalid use of .int. Usege: .int <name> <value>");
                break;
            }

            String varKey = stringSplit[1].trim().copy(mem);
            ulong? value = stringSplit[2].trim().to_ulong();
            if (catch err = value) {
                varKey.free(mem);
                io::printfn("Invalid number provided: %s | %s", stringSplit[2], err);
                break;
            }

            Variable v = { .type = INT, .value = value, .size = 0 };
            saveVar(varKey, v, proc);
        case "string":
            toReturn = true;
            String[] stringSplit = line.trim().split(tmem, " ", 3, true);
            if (stringSplit.len != 3) {
                io::printn("Invalid use of .string. Usege: .string <name> <value>");
                break;
            }

            DString builder;
            builder.init(tmem);
            builder.append(stringSplit[2].trim());
            builder.append('\0');
            String str = builder.copy_str(mem);
            char[] value = (char[])str;
            usz size = value.len * char::size;
            usz remainingSize = proc.dataSize - proc.dataOffset;
            String varKey = stringSplit[1].trim().copy(mem);

            if (size > remainingSize) {
                io::printfn("Not enough space on data heap. Remaining size %d bytes", remainingSize);
                mem::free(value.ptr);
                break;
            }


            Variable v = { .type = STRING, .value = (ulong)(proc.data + proc.dataOffset), .size = size };
            saveVar(varKey, v, proc, value);
        case "exit":
            io::printn("Quiting...");
            os::exit(0);
    }

    return toReturn;
}

fn bool saveVar(String varKey, Variable v, SubProcess* proc, char[] data = { }) {
    String testSource = string::format(tmem, "%s equ %s\nnop", varKey, v.value);
    if (catch err = assemble(tmem, testSource)) {
        io::printfn("Invalid variable. Make sure the variable name is not a nasm instruction or keyword.");
        return false;
    }

    if (v.type == STRING && data.len != v.size) {
        io::printfn("String len is not equal to variable size");
        return false;
    }

    proc.vars.set(varKey, v);

    if (v.type == STRING) {
        proc.dataOffset += v.size;
        libc::memcpy((void*)v.value, data.ptr, v.size);
    }

    io::printfn(
        "Successfully saved variable %s: 0x%x. Remaming data heap size: %d bytes",
        varKey,
        v.value,
        proc.dataSize - proc.dataOffset
    );

    return true;
}

fn void printReg(UserRegs* regs, String r) {
    $foreach $reg : UserRegs::members:
        if (r == $reg.name) {
            io::printfn("%s = 0x%x", r, regs.$reg);
            return;
        }
    $endforeach
    io::printn("Unknown register");
}

fn String toHex(Allocator allocator, char[] data, String sep = " ") => @pool() {
    DString s = dstring::temp_with_capacity(data.len * (2 + sep.len) + 1);
    foreach (i, b : data) {
        if (i) s.append(sep);
        s.appendf("%02x", b);
    }
    return s.copy_str(allocator);
}
