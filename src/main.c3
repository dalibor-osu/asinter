module asinter;

import libc;
import std::io;
import std::os::posix;

const int PTRACE_GETREGS = 12;
const int PTRACE_SETREGS = 13;
const int PTRACE_CONT = 7;
const int REG_BYTES = 64 / 8; // 64 bit

struct UserRegs {
    ulong r15;
    ulong r14;
    ulong r13;
    ulong r12;
    ulong rbp;
    ulong rbx;
    ulong r11;
    ulong r10;
    ulong r9;
    ulong r8;
    ulong rax;
    ulong rcx;
    ulong rdx;
    ulong rsi;
    ulong rdi;
    ulong origRax;
    ulong rip;
    ulong cs;
    ulong eflags;
    ulong rsp;
    ulong ss;
    ulong fsBase;
    ulong gsBase;
    ulong ds;
    ulong es;
    ulong fs;
    ulong gs;
}

fn void UserRegs.zeroGeneralPurpose(&self) {
    self.r15 = 0;
    self.r14 = 0;
    self.r13 = 0;
    self.r12 = 0;
    self.r11 = 0;
    self.r10 = 0;
    self.r9 = 0;
    self.r8 = 0;
    self.rax = 0;
    self.rbx = 0;
    self.rcx = 0;
    self.rdx = 0;
    self.rsi = 0;
    self.rdi = 0;
    self.rbp = 0;
}

fn int main(String[] args) {
    SubProcess subProcess;
    if (catch subProcess.init()) return 1;
    if (catch subProcess.start()) return 1;

    CInt? waitStatus = subProcess.waitPidCheck();
    if (catch err = waitStatus) {
        io::printfn("waitPidCheck returned an error | %s", err);
        return 1;
    }

    if (!posix::wIFSTOPPED(waitStatus)) {
        io::printn("waitpid failed: status is not STOPPED");
        return 1;
    }

    if (posix::wSTOPSIG(waitStatus) != libc::SIGSTOP) {
        io::printn("waitpid failed: signal is not SIGSTOP");
        return 1;
    }

    CLong pTraceResult = ptrace(0x4200, subProcess.pid, null, (void*)0x100000);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_SETOPTIONS:PTRACE_O_EXITKILL");
        return 1;
    }

    UserRegs subProcessRegs;
    pTraceResult = ptrace(PTRACE_GETREGS, subProcess.pid, null, &subProcessRegs);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_GETREGS");
        return 1;
    }

    subProcessRegs.zeroGeneralPurpose();
    subProcessRegs.rsp = (ulong)subProcess.stack + subProcess.stackSize;
    subProcessRegs.origRax = (ulong)-1;

    pTraceResult = ptrace(PTRACE_SETREGS, subProcess.pid, null, &subProcessRegs);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_SETREGS");
        return 1;
    }

    pTraceResult = ptrace(PTRACE_CONT, subProcess.pid, null, null);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_SETREGS");
        return 1;
    }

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
            if (checkBuiltIn(line, &subProcessRegs, &subProcess)) continue MAIN;

            DString builder;
            builder.init(tmem);
            subProcess.vars.@each(; key, value) {
                if (value.type != STRING) continue;
                String append = string::format(tmem, "%s equ %s\n", key, value.address);
                builder.append(append);
            };
            builder.append(line);

            char[]? bytes = assemble(tmem, builder.copy_str(tmem), org: (ulong)subProcess.code);
            if (catch err = bytes) {
                io::printfn("Failed to assemble line | %s", err);
                continue;
            }

            String hex = toHex(tmem, bytes);
            if (bytes.len >= subProcess.codeSize) {
                io::printfn("Operation is too long | %s", hex);
                continue;
            }

            libc::memcpy(subProcess.code, bytes.ptr, bytes.len * char::size);
            libc::memset(subProcess.code + bytes.len * char::size, 0xCC, 1);

            subProcessRegs.rip = (ulong)subProcess.code;

            pTraceResult = ptrace(PTRACE_SETREGS, subProcess.pid, null, &subProcessRegs);
            if (pTraceResult == -1) {
                io::printn("Failed calling ptrace:PTRACE_SETREGS");
                return 1;
            }

            pTraceResult = ptrace(PTRACE_CONT, subProcess.pid, null, null);
            if (pTraceResult == -1) {
                io::printn("Failed calling ptrace:PTRACE_SETREGS");
                return 1;
            }

            CInt? instructionStatus = subProcess.waitPidCheck();
            if (catch err = instructionStatus) {
                io::printn("waitPidCheck returned an error");
                return 1;
            }

            if (!posix::wIFSTOPPED(instructionStatus)) {
                io::printn("waitpid failed: status is not STOPPED");
                return 1;
            }

            if (posix::wSTOPSIG(instructionStatus) != libc::SIGTRAP) {
                io::printn("waitpid failed: signal is not SIGSTOP");
                return 1;
            }

            pTraceResult = ptrace(PTRACE_GETREGS, subProcess.pid, null, &subProcessRegs);
            if (pTraceResult == -1) {
                io::printn("Failed calling ptrace:PTRACE_GETREGS");
                return 1;
            }
        };
    }
    return 0;
}

fn bool checkBuiltIn(String line, UserRegs* regs, SubProcess* proc) => @pool() {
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
            printReg(regs, split[1].trim());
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
                io::printfn("%s %s at 0x%x:\t%s", value.type, keyVal, value.address, (ZString)value.address);
            };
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
            char[] value = (char[])builder.copy_str(mem);
            usz size = value.len * char::size;

            Variable v = { .type = STRING, .address = proc.data + proc.dataOffset, .size = size };
            proc.dataOffset += size;
            proc.vars.set(stringSplit[1].trim().copy(mem), v);
            libc::memcpy(v.address, value.ptr, size);
        case "exit":
            io::printn("Quiting...");
            os::exit(0);
    }

    return toReturn;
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
