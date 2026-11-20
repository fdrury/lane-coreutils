# coreutils in Lane

GNU coreutils, rewritten in Lane, as a showcase: small, everyday tools
whose behaviour is pinned down by GNU's, built by `lane build` into static
Linux executables (no libc, no linker) and compared byte for byte with the
real tools. The aim is to pass GNU's own test suite eventually.

This is the first chunk: the simplest tools, on the provisional process
built-ins (arguments, raw bytes in and out, files, the exit status; design
notes 13.10), which the language owner will redesign.

## Status

Compared with GNU coreutils 9.4 (Ubuntu, WSL 2) by `tests/compare.sh`:
89 cases, all identical (standard output, standard error, exit status).

| Tool | Supported | Cases | Not yet |
|------|-----------|-------|---------|
| `true` | ignores its arguments | 2, same | `--help`, `--version` |
| `false` | exit status 1 | 2, same | `--help`, `--version` |
| `echo` | `-n`, `-e`, `-E` (combined: `-neE`); every escape of `-e` (`\\ \a \b \c \e \f \n \r \t \v \0NNN \NNN \xHH`); bytes passed through | 12, same | `--help`, `--version`, `POSIXLY_CORRECT` |
| `yes` | words, or `y`; written in 8 KiB blocks; stops when the reader goes (`yes \| head`) | 4, same | lines over 64 KiB, `--help` |
| `cat` | files, `-`, standard input; any bytes; missing files, folders, unreadable files reported and skipped | 11, same | every option (`-n`, `-A`, ...); "input file is output file" |
| `head` | `-n N`, `-nN`, `-N`, default 10; headers for several files; `-` and standard input; options anywhere before `--`; bad numbers, missing files, folders | 18, same | `-c`, `-q`, `-v`, negative `N`, size suffixes (`1K`) |
| `wc` | `-l`, `-w`, `-c` and combinations, default all three; several files with a total; GNU's column widths; options anywhere; missing files and folders | 16, same | `-m`, `-L`, `--files0-from`; multibyte words; a redirected file as standard input is sized like a pipe |
| `basename` | `NAME [SUFFIX]`, trailing slashes, roots, empty names, missing and extra operands | 9, same | `-a`, `-s`, `-z` |
| `dirname` | any number of names | 3, same | `-z` |
| `seq` | `LAST`, `FIRST LAST`, `FIRST INCR LAST`, whole numbers of up to 18 digits, either direction; zero increments, bad and extra operands | 12, same | decimal numbers, `-s`, `-w`, `-f` |

`tee` and `pwd` are not written yet: they need writing to a named file
and the current folder, which the process built-ins don't offer.

Error messages are GNU's in the C locale, with GNU's quoting:
`cat: 'a b': No such file or directory` (quoted only when needed),
`head: cannot open 'x' for reading: ...` (always quoted). Names with
control bytes or bytes beyond ASCII are written as they are; GNU writes
them as escapes (`$'\302\240'`).

## Layout

- `lane.bakery`: the project root.
- `coreutils.recipe`: the records the tools share (`Escape` for `echo -e`,
  `Counts` for `wc`).
- `common/bytes`: comparing argument bytes with text, parsing whole
  numbers from bytes, and path parts (GNU's `last_component`).
- `common/report`: GNU's messages and quoting on standard error.
- One `.lane` file per tool, each starting at `procedure main(void)`.
- `tests/compare.sh`: the comparison with GNU.

## Build and test

```
lane build cat.lane --start main --target linux-x86-64 -o build/linux/cat
lane run cat.lane --start main -- a.txt -      # the VM, on any system
bash tests/compare.sh                          # on Linux, or in WSL
```

`compare.sh` builds every tool for Linux (with `LANE`, by default stage
0's release build: `lane.exe` from WSL), makes its fixtures in a temporary
folder (text, binary bytes, a missing newline, a 70 KB line, a 1 MB file,
a folder, an unreadable file, a name with a space), and runs each case on
GNU's tool and on Lane's, with standard input from a pipe. `-v` lists
every case. On Windows, `lane build` writes a Windows executable by
default; the tools run there too, except where Windows differs (its error
texts, and folders, which it won't open).

## What the GNU test suite would take

GNU's tests (`tests/` in coreutils, run by `make check`) are shell and
Perl scripts that call the tools from a built coreutils tree, using many
options this chunk lacks, plus helpers (`getlimits`, `env`, `printf`) and
GNU's `--help`/`--version`. To run them:
- install the Lane tools under GNU's names in a coreutils build tree (or a
  `PATH` ahead of it) and run the test scripts per tool, starting with
  `tests/misc/{true,false,echo,yes,basename,dirname,seq}*.sh`,
  `tests/cat`, `tests/head`, and `tests/wc`;
- add `--help` and `--version` to every tool (the tests check that they
  exist and exit 0), and the options the scripts use;
- expect failures from the blockers below (locales and multibyte text,
  signals, file metadata), and record each one, as AoC findings are
  recorded.

## Blockers

Language and library pieces other tools need, with the tools they block:

| Missing piece | Tools it blocks |
|---------------|-----------------|
| **UTF-8 and multibyte text** (text is 7-bit ASCII; tools now see bytes) | `wc -m`, `wc -L`, `cut -c`, `fold`, `fmt`, `expand`/`unexpand`, `tr` with classes, `sort`/`uniq` by character, `printf %ls`, every tool's quoting of non-ASCII names |
| **Directories**: listing, walking, creating, removing | `ls`, `du`, `mkdir`, `rmdir`, `rm -r`, `cp -r`, `mv`, `install`, `find`-like options of others |
| **File metadata** (`stat`: type, size, times, owner, links, inode) | `ls -l`, `stat`, `du`, `df`, `test`/`[`, `wc` (a redirected regular file's width), `cp -p`, `touch`, `cat` ("input file is output file"), `tail -f` |
| **Writing named files**, appending, creating with modes; links | `tee`, `cp`, `mv`, `dd`, `split`, `csplit`, `install`, `ln`, `link`, `truncate`, `shred` |
| **Permissions and ownership** (`chmod`, `chown`, `umask`, ids) | `chmod`, `chown`, `chgrp`, `id`, `whoami`, `groups`, `install`, `mkdir -m` |
| **Time** (clock, time zones, formatting, sleeping) | `date`, `touch`, `sleep`, `timeout`, `ls -l`, `stat`, `uptime`, `pr` (headers) |
| **Signals** (handling, sending, the default actions) | `kill`, `timeout`, `nohup`, `trap`-like cleanup in `sort`/`split`; `yes` relies on the default `SIGPIPE` action today |
| **Environment** (variables, running other programs) | `env`, `printenv`, `nice`, `nohup`, `timeout`, `chroot`, `stdbuf`, `pwd -L` (`PWD`), `POSIXLY_CORRECT` everywhere |
| **The current folder** (`getcwd`, `chdir`) | `pwd`, `realpath`, `readlink -f`, `env -C` |
| **Locales** (messages, collation, number formats) | `sort`, `uniq`, `comm`, `join`, `ls` (order), `numfmt`, `printf` (`%'d`), every tool's messages outside the C locale |
| **Regular expressions** | `csplit`, `expr`, `nl -b p`, `tac -r`, `ptx` |
| **Large-input sorting** (temporary files, merging beyond static memory) | `sort`, `tsort`, `uniq` on unsorted input via `sort`, `shuf` |
| **Decimal numbers** (fixed point or floats; Lane has `_q` and `_f` planned) | `seq` with fractions, `printf %f`, `numfmt`, `sleep 0.5`, `timeout 1.5` |
| **Seeking and positioned reads** (`lseek`, `pread`) | `tail` (from the end of a file), `tac`, `dd skip=`, `truncate`, `split -n` |

The process built-ins themselves are provisional (design notes 13.10):
fixed 64 KiB chunks, file numbers as plain whole numbers, and arguments
that can't be longer than a chunk.
