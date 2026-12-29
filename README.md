# asinter
A simple assembly "interpreter" for x64 Linux.

<p align="center">
  <img width="578" height="468" alt="image" src="https://github.com/user-attachments/assets/889100e9-287a-450b-8ee3-2a8310262c8c" />
  <p align="center">
    This example creates a variable called path, then uses it to create a file using creat syscall, closes it using its fd and close syscall, then deletes it using unlink syscall.
  </p>
</p>

## Usage

- Clone repo
- Run `c3c build`
- run the executable in `build/`

Any valid x86_64 nasm assembly instruction line should be valid, but try it on your own risk.

### Variables

asinter supports string variables for easier use. They can be declaired using `.string` command:

```
.string <name> <value>
```

These are then prepended in each line assembly, so they can be referenced using their name:

```
|> .string path /home/user/test.txt
|> mov rdi, path
```

### Built in functions

Built in functions are called with `.` prefix. These are available for now:

- `.exit` - exists the app
- `.printVars` - prints declared variables (theres currently no way to clear them, they can be overwritten tho)
- `.getReg` - prints a value of a register (example: `.getReg rax`)
- `.string` - described in a section above
