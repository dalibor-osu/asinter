module asinter;

import libc;
import std::io;
import std::os;
import std::os::posix;
import std::collections::map;

extern fn CInt fork();
extern fn CLong ptrace(usz ptraceRequest, Pid_t pid, void* addr, void* data);

excuse MAP_FAILED, FORK_ERROR, WAIT_ERROR;

const int TRACEME = 0;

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

enum VariableType {
    STRING,
    INT
}

struct Variable {
    ulong value;
    usz size;
    VariableType type;
}

struct SubProcess {
    void* code;
    usz codeSize;
    void* stack;
    usz stackSize;
    void* data;
    usz dataSize;
    usz dataOffset;
    HashMap{String, Variable} vars;
    Pid_t pid;
    UserRegs regs;
}

fn void? SubProcess.init(&self) {
    self.codeSize = (usz)posix::getpagesize(); // should be 4 KBs
    self.code = posix::mmap(
        null,
        self.codeSize,
        posix::PROT_READ | posix::PROT_WRITE | posix::PROT_EXEC,
        posix::MAP_SHARED | posix::MAP_ANONYMOUS,
        -1,
        0
    );

    if ((iptr)self.code == -1) {
        io::printn("Failed to MMAP code");
        return MAP_FAILED~;
    }

    self.stackSize = self.codeSize * 16; // should be 64 KBs
    self.stack = posix::mmap(null, self.stackSize, posix::PROT_READ | posix::PROT_WRITE, posix::MAP_SHARED | posix::MAP_ANONYMOUS, -1, 0);

    self.dataSize = 4096;
    self.data = posix::mmap(null, self.dataSize, posix::PROT_READ | posix::PROT_WRITE, posix::MAP_SHARED | posix::MAP_ANONYMOUS, -1, 0);

    if ((iptr)self.stack == -1) {
        io::printn("Failed to MMAP stack");
        return MAP_FAILED~;
    }

    self.vars.init(mem);
}

fn void SubProcess.deinit(&self) {
    mem::free(self.code);
    self.codeSize = 0;

    mem::free(self.stack);
    self.stackSize = 0;

    mem::free(self.data);
    self.dataSize = 0;
    self.dataOffset = 0;

    self.vars.@each(; key, value) {
        key.free(mem);
        if (value.type == STRING) {
            mem::free((void*)value.value);
        }
    };

    self.vars.free();
    self.pid = -1;
    self.regs = { };
}

fn void? SubProcess.start(&self) {
    Pid_t pid = fork();
    if (pid == -1) {
        io::printn("Failed to fork() process");
        return FORK_ERROR~;
    }

    if (pid != 0) {
        self.pid = pid;
        return;
    }

    ptrace(TRACEME, 0, null, null);
    posix::raise(libc::SIGSTOP);
    libc::_exit(0);
}

fn CInt? SubProcess.waitpid(&self) {
    CInt status;
    Pid_t pid = posix::waitpid(self.pid, &status, 0);

    if (self.pid != pid) {
        io::printn("waitpid failed: pid does not match");
        return WAIT_ERROR~;
    }

    return status;
}

fn void? SubProcess.cont(&self) {
    CLong pTraceResult = ptrace(PTRACE_CONT, self.pid, null, null);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_SETREGS");
        return PTRACE_ERROR~;
    }
}

excuse PTRACE_ERROR;
fn void? SubProcess.loadRegs(&self) {
    CLong pTraceResult = ptrace(PTRACE_GETREGS, self.pid, null, &self.regs);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_GETREGS");
        return PTRACE_ERROR~;
    }
}

fn void? SubProcess.setRegs(&self) {
    CLong pTraceResult = ptrace(PTRACE_SETREGS, self.pid, null, &self.regs);
    if (pTraceResult == -1) {
        io::printn("Failed calling ptrace:PTRACE_SETREGS");
        return PTRACE_ERROR~;
    }
}
