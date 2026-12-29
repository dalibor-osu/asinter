# asinter
A simple assembly "interpreter" for x64 Linux.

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

`.exit` - exists the app
`.printVars` - prints declared variables (theres currently no way to clear them, they can be overwritten tho)
`.getReg` - prints a value of a register (example: `.getReg rax`)
`.string` - described in a section above
