# coreutils in Lane

GNU coreutils, rewritten in Lane, as a showcase: small, everyday tools
whose behaviour is pinned down by GNU's, built by `lane build` into static
Linux executables (no libc, no linker) and compared byte for byte with the
real tools. The aim is to pass GNU's own test suite eventually.

Two chunks so far: the simplest tools, then the text filters and the
tools that write files, on the process built-ins (design notes 13.10).
Raw data is an array of `byte` (LN-246), and the exit status is the start
procedure's result, a status choice each tool declares with its exit
codes (R37, R122); arguments, files, and the current
folder are still provisional, for the language owner to redesign
(LN-163, LN-166 to LN-169).

## Status

Compared with GNU coreutils 9.4 (Ubuntu, WSL 2) by `tests/compare.sh`:
340 cases, all identical (standard output, standard error, exit status),
of which 7 check our documented static-memory limits instead (GNU has
none there).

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
| `tee` | files, `-a` (`--append`); options anywhere before `--`; `-` is a file, as in GNU; files that can't be opened or written (`/dev/full`) reported and dropped, the copy goes on; up to 1024 files | 14, same | `-i`, `-p`, `--output-error` |
| `pwd` | the current folder (`-P`, the default); operands ignored with GNU's warning | 6, same | `-L` naming the folder by `PWD` (accepted, but names it as `-P` does: no environment yet) |
| `tr` | SET1 [SET2]; escapes (`\NNN`, `\n` ...), ranges, the C locale's classes (`[:alpha:]` ..., `[:lower:]`/`[:upper:]` case mapping), `[=c=]`, `[c*n]`, `[c*]`; `-c`/`-C`, `-d`, `-s`, `-t` and their long forms; every GNU usage and set error, and its warnings | 37, same (1 a limit) | `-A`; abbreviated long options; sets over 65536 bytes written out (static memory) |
| `uniq` | adjacent lines; `-c`, `-d`, `-u` and combinations (`--count`, `--repeated`, `--unique`); `[INPUT [OUTPUT]]` (`-` for either; OUTPUT emptied first); options anywhere; a last line without a newline; missing and folder inputs, unwritable outputs (`/dev/full`), extra operands, bad options | 24, same (1 a limit) | `-D`, `-f`, `-s`, `-w`, `-i`, `-z`, `--group` (refused as not supported); lines over 64 KiB (an error: the line held is static memory); long-option abbreviations |
| `cut` | `-b`, `-c` (bytes), `-f` with `-d` (`''` is byte 0), `-s`, `--complement`, `--output-delimiter`, `-z`, `-n` (ignored); lists `1,3-5,7-` and `-3`, merged as GNU merges them; long options and their prefixes; every list and option-mix error of GNU's; missing files, folders | 41, same (1 a limit) | `-d` newline; UTF-8 characters; over 1023 ranges, positions over 18 digits, first fields over 64 KiB with `-f` (static memory) |
| `nl` | default style (`-b t`, `%6d\t`, unnumbered lines as spaces); `-b`/`-h`/`-f` `a`, `t`, `n`; `-w`, `-s`, `-n ln\|rn\|rz`, `-v`, `-i`, `-p`; section delimiters `\:\:\:`, `\:\:`, `\:`; numbering across files, `-`; GNU's errors for bad styles, formats, widths, numbers | 25, same | `-b pBRE` (regular expressions), `-d`, `-l`, long options (refused as not supported) |
| `fold` | `-w N`, `-wN`, `-N`; `-s`, `-b` (`--spaces`, `--bytes`), clustered (`-sb3`); GNU's column rules (tab, backspace, carriage return); files and `-`; bad and zero widths; missing files, folders | 22, same (1 a limit) | `--width`; widths over 64 KiB on lines that long (an error: static memory) |
| `tail` | `-n N`, `-nN`, `-n -N`, `--lines`, `-n +N`, `-c [+]N`, older `-3`, `+3`, `-3c`, `-2l`, `-3b`; `-q`, `-v`; headers; `-` and standard input; GNU's number errors (up to 2^64-1); missing files, folders; the last lines kept in a 1 MiB ring of static memory | 40, same (2 limits) | `-f`, `-F`, `--retry`, `--pid`, `-s`, `-z`, size suffixes (`2K`); ends over 1 MiB (an error); reads files from the start, not the end |
| `paste` | files side by side (`-` shares standard input), `-s`, `-d LIST` with `\n \t \\ \0` escapes, `--serial`, `--delimiters=`; missing files, folders | 19, same (1 a limit) | `-z`; more than 32 files side by side (each holds a chunk of static memory) |
| `sum` | BSD's sum (`-r`, the default) and System V's (`-s`, `--sysv`), the last one counting, in GNU's columns; files, `-`, standard input; missing files, folders | 13, same | |
| `cksum` | POSIX's CRC and the size, GNU's default; files, `-`, standard input; missing files, folders | 10, same | `-a` (other digests), `--tag`, `--untagged`, `-l`, `-c` |

`--help` and `--version` are missing from every tool (LN-185). A documented limit
(`limit` cases in `compare.sh`) ends with a clear message on standard
error and exit status 1, never a wrong result.

Error messages are GNU's in the C locale, with GNU's quoting:
`cat: 'a b': No such file or directory` (quoted only when needed),
`head: cannot open 'x' for reading: ...` (always quoted). Names with
control bytes or bytes beyond ASCII are written as they are; GNU writes
them as escapes (`$'\302\240'`).

## Layout

- `lane.bakery`: the project root.
- `coreutils.recipe`: the records the tools use (`Escape` for `echo -e`,
  `Counts` for `wc`, `Unescaped` and `Set_Bytes` for `tr`, `Cut_List`
  for `cut`).
- `common/bytes`: comparing argument bytes with text, parsing whole
  numbers from bytes, and path parts (GNU's `last_component`).
- `common/report`: GNU's messages and quoting on standard error (files
  that can't be opened or read, invalid options, missing arguments,
  extra operands).
- `common/options`: GNU's long options (`--name`, `--name=value`,
  `--name value`, shortened names) and their errors.
- `common/checksums`: POSIX's CRC (`cksum`) and BSD's and System V's
  sums (`sum`).
- `status.recipe`: each tool's status, a choice (`Head_Status`, with
  `SUCCESS__HEAD_STATUS` and `FAILED__HEAD_STATUS`), and its encoding to
  GNU's exit codes (`encoding exit_code of Head_Status {
  SUCCESS__HEAD_STATUS is 0, FAILED__HEAD_STATUS is 1, }`, R122). `true`
  and `echo` can't fail, and `false` always does.
- One `.lane` file per tool, each starting at a procedure named after the
  tool that gives its status: `procedure head__head_status(void)` (LN-260),
  so `compare.sh` builds each tool with `--start TOOL__TOOL_status`. A
  helper that can fail gives its status back (`procedure
  copied__cat_status(...)`), and `worse__cat_status` combines two.
- `tests/compare.sh`: the comparison with GNU.

## Build and test

```
lane build cat.lane --start cat__cat_status --target linux-x86-64 -o build/linux/cat
lane run cat.lane --start cat__cat_status -- a.txt -   # the VM, on any system
bash tests/compare.sh                          # on Linux, or in WSL
bash tests/compare.sh -v tr cut                # only some tools, each case
```

`compare.sh` builds every tool for Linux (with `LANE`, by default stage
0's release build: `lane.exe` from WSL), makes its fixtures in a temporary
folder (text, binary bytes, a missing newline, a 70 KB line, a 1 MB file,
a folder, an unreadable file, a name with a space), and runs each case on
GNU's tool and on Lane's, with standard input from a pipe. A `scripted`
case runs a short script in a fresh folder with each tool, for what a
tool leaves in files (`tee`, `uniq`'s output); a `limit` case checks one
of our documented static-memory limits. `-v` lists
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
| **UTF-8 and multibyte text** (LN-170) (text is 7-bit ASCII; tools now see bytes) | `wc -m`, `wc -L`, `cut -c` and `fold` by character (they count bytes now), `fmt`, `expand`/`unexpand`, `tr` classes beyond ASCII, `sort`/`uniq` by character, `printf %ls`, every tool's quoting of non-ASCII names |
| **Directories** (LN-171): listing, walking, creating, removing | `ls`, `du`, `mkdir`, `rmdir`, `rm -r`, `cp -r`, `mv`, `install`, `find`-like options of others |
| **File metadata** (LN-172) (`stat`: type, size, times, owner, links, inode) | `ls -l`, `stat`, `du`, `df`, `test`/`[`, `wc` (a redirected regular file's width), `cp -p`, `touch`, `cat` ("input file is output file"), `tail -f` |
| **File modes, links, renaming, removing** (LN-173) (writing, creating, and appending to named files now exist) | `cp`, `mv`, `dd`, `install`, `ln`, `link`, `truncate`, `shred`, `rm`, `unlink` |
| **Permissions and ownership** (LN-174) (`chmod`, `chown`, `umask`, ids) | `chmod`, `chown`, `chgrp`, `id`, `whoami`, `groups`, `install`, `mkdir -m` |
| **Time** (LN-175) (clock, time zones, formatting, sleeping) | `date`, `touch`, `sleep`, `timeout`, `ls -l`, `stat`, `uptime`, `pr` (headers) |
| **Signals** (LN-176) (handling, sending, the default actions) | `kill`, `timeout`, `nohup`, `trap`-like cleanup in `sort`/`split`; `yes` relies on the default `SIGPIPE` action today |
| **Environment** (LN-177) (variables, running other programs) | `env`, `printenv`, `nice`, `nohup`, `timeout`, `chroot`, `stdbuf`, `pwd -L` (`PWD`), `POSIXLY_CORRECT` everywhere |
| **Changing the current folder** (LN-178) (`chdir`) and resolving paths (reading the current folder now exists) | `realpath`, `readlink -f`, `env -C` |
| **Locales** (LN-179) (messages, collation, number formats) | `sort`, `uniq`, `comm`, `join`, `ls` (order), `numfmt`, `printf` (`%'d`), every tool's messages outside the C locale |
| **Regular expressions** (LN-180) | `csplit`, `expr`, `nl -b p`, `tac -r`, `ptx` |
| **Large-input sorting** (LN-181) (temporary files, merging beyond static memory) | `sort`, `tsort`, `uniq` on unsorted input via `sort`, `shuf` |
| **Decimal numbers** (LN-182) (fixed point or floats; Lane has `_q` and `_f` planned) | `seq` with fractions, `printf %f`, `numfmt`, `sleep 0.5`, `timeout 1.5` |
| **Seeking and positioned reads** (LN-183) (`lseek`, `pread`) | `tail` (reads a whole file today, and keeps its end in a 1 MiB ring), `tac`, `dd skip=`, `truncate`, `split -n` |
| **Larger or growable static buffers** (LN-184) (a held line, field, or set is limited to what a tool declares; R5 forbids a heap) | `uniq` (lines over 64 KiB), `cut -f` (first fields over 64 KiB), `fold` (widths over 64 KiB), `tail` (ends over 1 MiB), `paste` (over 32 files side by side), `sort`, `join` |

The process built-ins themselves are provisional (design notes 13.10):
fixed 64 KiB chunks, file numbers as plain whole numbers, and arguments
that can't be longer than a chunk (LN-165, LN-167, LN-163).

## Language findings

What writing these tools showed about Lane, for the language owner. Each
has an excerpt, the rule involved, and a suggested fix; none is worked
around silently.

1. **A value chosen by a condition needs a placeholder.** (LN-014) Every variable
   is initialized where it is declared, and declarations come first (R97),
   so `tee` writes a value that is always replaced:
   `variable open__open_result := FAILED__OPEN_RESULT(OTHER__FILE_ERROR);`
   then assigns `append_file(...)` or `create_file(...)` in the arms.
   Calling `create_file` as the initializer would have emptied the file
   before `-a` was looked at (a real bug, found by the comparison). The
   placeholder is the dead value R100 forbids in spirit. Suggested fix:
   allow `variable x__t;` with no value when the checker proves every
   path assigns it before it is read (definite assignment, as in Ada,
   Java, and Rust).
2. **Procedures couldn't give results (R37), so reading state couldn't be
   factored out.** (LN-015) Fixed: a procedure may give one result, read
   as the whole value of a declaration, an assignment, or a `return`
   (LN-252), so a helper gives back its status (`copied__cat_status`,
   R122) or what it read. `paste`, `uniq`, and `nl`
   still keep their reading inline, as written before.
3. **Every use of a `Byte_Chunk` repeated its size.** (LN-165) Fixed:
   `argument(k)` is a view of the argument's exact bytes, and a read gives
   `data__byte` with `size__count_i` (LN-246), so a read is
   `read__read_result.data__byte[first for read__read_result.size__count_i]`.
4. **Each `write_file` is an outcome to handle (R38).** (LN-061) Ten lines of `on`
   per write in `tee`, where most callers only want to stop or report.
   That is the rule working, but a guard form for outcomes, like the one
   for nulls (R91: `leave ... if x is null;`), would keep the failure
   arm visible and short: `leave context_x if w is FAILED__WRITE_RESULT;`.
5. **A record named `..._Set` reads as a collection (R89).** (LN-093)
   `record Byte_Set {...}` with `first__byte_set` gives L0821 and L0807,
   whose messages never name the clash with the collection suffix
   (`tr` renamed it `Set_Bytes`). Suggested fix: refuse a record type
   name ending in a collection kind where the recipe declares it, naming
   R89.
6. **A guard only fits `leave`, `restart`, and `return` (R47, R51).** (LN-060)
   `length__count_i += 1 if not in__flag;` is a parse error (L0201), so
   `tr` writes `restart context_count if in__flag;` before the increment.
   Suggested fix: allow a trailing guard on `++`, `--`, `+=`, and `-=`.
7. **Text has no `\b` escape (L0103).** (LN-077) `fold` writes `to_byte(8)` for
   backspace. Suggested fix: add `\b`, or a general `\xHH`.
8. **A narrower parameter range is checked only at run time (R22, R98).** (LN-084)
   `fold` passes a column declared `0 to COLUMN_LIMIT` to a parameter
   declared `0 to COLUMN_LIMIT - 8` with no compile-time report. Suggested
   fix: report the narrowing at the call, or ask for a proof.
9. **Native back end, not the language:** (LN-119) a for-each over a view of an
   array that the body changes doesn't compile natively (L0701; `uniq`
   uses a counted loop), and a hex literal passed as a `bits8` argument
   is refused natively (L0701; `to_bits8(65)` works), though the VM runs
   both.
