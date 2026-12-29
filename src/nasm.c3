// #thanksClaude
module asinter @feat(POSIX);
import std::io, std::os::process;

extern fn char* mkdtemp(char* template) @local;

excuse {
    TEMP_DIR_FAILED,
    ASSEMBLY_FAILED,
    NO_OUTPUT,
}

<*
 Assemble source text with nasm and return the raw machine code.

 Do not pass untrusted text: nasm directives such as incbin can read files.

 @param allocator : `Allocates the returned bytes, which the caller must free`
 @param source : `One instruction, or several separated by newlines`
 @param bits : `Target mode`
 @param org : `Address of the first byte, which affects relative jumps and calls`
 @param [inout] messages : `Optional, receives nasm's errors and warnings. Initialized with allocator if needed`
 @require bits == 16 || bits == 32 || bits == 64 : `bits must be 16, 32 or 64`
 @return? TEMP_DIR_FAILED, ASSEMBLY_FAILED, NO_OUTPUT
*>
fn char[]? assemble(Allocator allocator, String source, int bits = 64, ulong org = 0, DString* messages = null) {
    // An uninitialized DString would allocate from the pool below and dangle on return.
    if (messages && !*messages) messages.init(allocator);
    @pool() {
        Path tmp = path::temp_directory(tmem)!;
        ZString template = string::tformat_zstr("%s/nasm-XXXXXX", (String)tmp);
        if (!mkdtemp((char*)template)) return TEMP_DIR_FAILED~;
        String dir = template.str_view();
        defer (void)path::rmdir(dir);

        String src = string::tformat("%s/in.asm", dir);
        String out = string::tformat("%s/out.bin", dir);
        defer (void)file::delete(src);
        defer (void)file::delete(out);

        file::save(src, string::tformat("bits %d\norg %d\n%s\n", bits, org, source))!;

        // A single pipe for both streams, drained before join(), cannot deadlock.
        Process p = process::spawn({ "nasm", "-f", "bin", "-o", out, src }, INHERIT_ENV | STDERR_TO_STDOUT)!;
        defer p.destroy();
        defer catch (void)p.join();

        char[1024] buffer;
        while (sz n = p.read_stdout(&buffer, buffer.len)!) {
            if (messages) messages.append((String)buffer[:n]);
        }
        if (p.join()! != 0) return ASSEMBLY_FAILED~;

        char[] code = file::load(allocator, out)!;
        if (!code.len) {
            alloc::free(allocator, code.ptr);
            return NO_OUTPUT~;
        }
        return code;
    };
}
