module asinter;

import libc;
import std::io;
import std::os;
import std::os::posix;
import std::collections::map;

extern fn CInt fork();
extern fn CLong ptrace(usz ptraceRequest, Pid_t pid, void* addr, void* data);

excuse MAP_FAILED;

enum VariableType {
    STRING,
    INT
}

struct Variable {
    void* address;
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

const int TRACEME = 0;

excuse FORK_ERROR;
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

excuse WAIT_ERROR;
fn CInt? SubProcess.waitPidCheck(&self) {
    CInt status;
    Pid_t pid = posix::waitpid(self.pid, &status, 0);

    if (self.pid != pid) {
        io::printn("waitpid failed: pid does not match");
        return WAIT_ERROR~;
    }

    return status;
}
