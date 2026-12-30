# coreutils in Lane

GNU coreutils, rewritten in Lane, as a showcase: small, everyday tools
whose behaviour is pinned down by GNU's, built by `lane build` into static
Linux executables (no libc, no linker) and compared byte for byte with the
real tools. The aim is to pass GNU's own test suite eventually.

Four chunks so far: the simplest tools; the text filters and the tools
that write files; the tools that sort, join, encode, sum, and split
(`sort`, `join`, `base64`, `md5sum`, `split`, ...); then more digests
(`sha224sum` to `sha512sum`, `b2sum`), `basenc`, `tsort`, `fmt`, `pr`,
`numfmt`, `expr`, `test` and `[`, `printf`, and `seq`'s options, all on
the process built-ins (design notes 13.10), with no new built-in.
Raw data is an array of `byte` (LN-246), and the exit status is the start
procedure's result, a status choice each tool declares with its exit
codes (R37, R122); arguments, files, and the current
folder are still provisional, for the language owner to redesign
(LN-163, LN-166 to LN-169).

**Provenance and licence.** These tools are written in Lane to match GNU
coreutils byte for byte (`tests/compare.sh`). Several of them follow GNU's
own algorithms and structure (for example `fmt`, `tsort`, `test`, `expr`,
`sort`), so the collection is treated as a derivative of GNU coreutils and
is licensed, like GNU coreutils, under the GNU General Public License,
version 3 or later. The base64, base32 and basenc decoders were rewritten
clean-room from RFC 4648 and the Z85 specification. The Lane compiler
itself is a separate project under the Apache License 2.0; a GPL program
written in Lane does not change the compiler's licence.

## Getting the compiler

The tools are built with Lane's compiler, which is in the
[`lane`](https://github.com/fdrury/lane) repository. Build it with Rust
(no other dependencies):

```
git clone https://github.com/fdrury/lane.git
cd lane/language/stage0
cargo build --release
```

Then put `language/stage0/target/release` on your `PATH`, or set `LANE`
to the compiler for `tests/compare.sh`.

## Status

Compared with GNU coreutils 9.4, GNU grep 3.11 and GNU sed 4.9 (Ubuntu,
WSL 2) by `tests/compare.sh`: 2526 cases over 51 tools, all identical
(standard output, standard error, exit status), of which 78 check a documented
limit of ours
instead, where GNU has none: static memory, numbers over 18 digits, and
the refusals where Lane has no clock or file metadata (`pr`'s date,
`test -f`).

| Tool | Supported | Cases | Not yet |
|------|-----------|-------|---------|
| `true` | ignores its arguments | 2, same | `--help`, `--version` |
| `false` | exit status 1 | 2, same | `--help`, `--version` |
| `echo` | declared in `commands.recipe` (LN-198): `-n`, `-e`, `-E` (combined: `-neE`); every escape of `-e` (`\\ \a \b \c \e \f \n \r \t \v \0NNN \NNN \xHH`); bytes passed through; no options are declared, so every word is a word to write; up to 1024 words of 4096 bytes each (LN-1859) | 12, same | `--help`, `--version`, `POSIXLY_CORRECT` |
| `yes` | declared in `commands.recipe` (LN-198): words, or `y`; `--help`, `--version`; GNU's usage errors; written in 8 KiB blocks; stops when the reader goes (`yes \| head`); up to 256 words of 16384 bytes each (LN-1859) | 4, same | lines over 64 KiB |
| `cat` | declared in `commands.recipe` (LN-198), operands only: files, `-`, standard input; any bytes; missing files, folders, unreadable files reported and skipped; up to 1024 files of 4096 bytes a name (LN-1859) | 13, same (2 limits) | every option (`-n`, `-A`, ...); "input file is output file" | every option (`-n`, `-A`, ...); "input file is output file" |
| `head` | declared in `commands.recipe` (LN-198): `-n N`, `-nN`, `-N`, `--lines=N`, default 10; `-q` (`--quiet`, `--silent`), `-v` (`--verbose`), the last one winning; headers for several files; `-` and standard input; options clustered (`-qn1`) and anywhere before `--`; long-option prefixes; bad numbers, missing files, folders; GNU's usage errors; `--help` and `--version` | 30, same | `-c`, `-z` and their long forms (invalid options), negative `N`, size suffixes (`1K`), numbers over 18 digits; up to 1024 files of 4096 bytes a name |
| `wc` | declared in `commands.recipe` (LN-198): `-l`, `-w`, `-c` (`--lines`, `--words`, `--bytes`) and combinations, default all three; several files with a total; GNU's column widths; options anywhere; missing files and folders; `--help` and `--version` | 16, same | `-m`, `-L`, `--files0-from`, `--total` (refused as not supported yet); multibyte words; more than 1024 files (an error); a redirected file as standard input is sized like a pipe |
| `basename` | declared in `commands.recipe` (LN-198): `NAME [SUFFIX]`, trailing slashes, roots, empty names, missing and extra operands | 12, same (1 a limit) | `-a`, `-s`, `-z` |
| `dirname` | declared in `commands.recipe` (LN-198): any number of names | 4, same (1 a limit) | `-z` |
| `seq` | declared in `commands.recipe` (LN-198): `LAST`, `FIRST LAST`, `FIRST INCREMENT LAST`, whole numbers of up to 18 digits, either direction; `-s`, `-w` (negatives, `-0`), `-f` (one `%e %f %g %a` directive with flags, width, precision, written exactly for whole numbers, rounded to even as glibc does), long forms; options before operands, `-5` an operand, `--help`, `--version`; GNU's format, operand, and option errors | 97, same | decimal numbers (LN-182), over 18 digits, leading blanks; `-.5` read as an option |
| `tee` | declared in `commands.recipe` (LN-198): files, `-a` (`--append`); options clustered and anywhere before `--`; long-option prefixes; `-` is a file, as in GNU; files that can't be opened or written (`/dev/full`) reported and dropped, the copy goes on; GNU's usage errors; `--help` and `--version`; up to 1024 files of 4096 bytes a name | 17, same | `-i`, `-p`, `--output-error` (invalid options) |
| `pwd` | declared in `commands.recipe` (LN-198): the current folder (`-L`, `-P`, the default, the last one winning); `--help`, `--version`; operands ignored with GNU's warning | 11, same | `-L` naming the folder by `PWD` (accepted, but names it as `-P` does: no environment yet) |
| `tr` | declared in `commands.recipe` (LN-198): SET1 [SET2]; escapes (`\NNN`, `\n` ...), ranges, the C locale's classes (`[:alpha:]` ..., `[:lower:]`/`[:upper:]` case mapping), `[=c=]`, `[c*n]`, `[c*]`; `-c`/`-C`, `-d`, `-s`, `-t` and their long forms (shortened too), before the sets; `--help`, `--version`; every GNU usage and set error, and its warnings | 37, same (1 a limit) | `-A`; sets over 65536 bytes, as written or written out (static memory) |
| `uniq` | declared in `commands.recipe` (LN-198): adjacent lines; `-c`, `-d`, `-u` and combinations (`--count`, `--repeated`, `--unique`, shortened as GNU allows: `--cou`); `[INPUT [OUTPUT]]` (`-` for either; OUTPUT emptied first); options anywhere; a last line without a newline; missing and folder inputs, unwritable outputs (`/dev/full`), extra operands, bad and ambiguous options; `--help` and `--version`; file names up to 4096 bytes (LN-1859) | 27, same (1 a limit) | `-D`, `-f`, `-s`, `-w`, `-i`, `-z`, `--group`, `-N` (refused as not supported); lines over 64 KiB (an error: the line held is static memory) |
| `cut` | declared in `commands.recipe` (LN-198): `-b`, `-c` (bytes), `-f` with `-d` (`''` is byte 0), `-s`, `--complement`, `--output-delimiter`, `-z`, `-n` (ignored); lists `1,3-5,7-` and `-3`, merged as GNU merges them; long options and their prefixes; every list and option-mix error of GNU's; missing files, folders; `--help`, `--version` | 41, same (1 a limit) | `-d` newline; UTF-8 characters; over 1023 ranges, positions over 18 digits, first fields over 64 KiB with `-f` (static memory); two faults on one line may be reported in another order than GNU's; of two `-d` only the last is checked; a `-d` of more than one byte with no list gets the missing-list message |
| `nl` | declared in `commands.recipe` (LN-198): default style (`-b t`, `%6d\t`, unnumbered lines as spaces); `-b`/`-h`/`-f` `a`, `t`, `n`; `-w`, `-s`, `-n ln\|rn\|rz`, `-v`, `-i`, `-p`; section delimiters `\:\:\:`, `\:\:`, `\:`; numbering across files, `-`; every value of a style, the width, or the format checked and the last used (a style by its first byte, as in GNU); GNU's errors for bad styles, formats, widths, numbers; GNU's long names; `--help`, `--version` | 25, same | `-b pBRE` (regular expressions), `-d`, `-l` (refused as not supported); when two different options are bad, styles are reported before formats and widths, not in command-line order; a style, width, or format option given over 32 times, or with a value over 4096 bytes; more than 1024 files |
| `fold` | declared in `commands.recipe` (LN-198): `-w N`, `-wN`, `--width=N`, `-N` (inside a cluster too: `-sb3`); `-s`, `-b` (`--spaces`, `--bytes`); `--help`, `--version`; GNU's column rules (tab, backspace, carriage return); files and `-`; bad and zero widths; missing files, folders | 22, same (1 a limit) | a width of 0 followed by another `-w` (accepted, where GNU refuses it); widths over 64 KiB on lines that long (an error: static memory) |
| `tail` | declared in `commands.recipe` (LN-198): `-n N`, `-nN`, `-n -N`, `--lines`, `-n +N`, `-c [+]N`, older `-3`, `+3`, `-3c`, `-2l`, `-3b`; `-q`, `-v`; headers; `-` and standard input; GNU's number errors (up to 2^64-1); missing files, folders; the last lines kept in a 1 MiB ring of static memory | 40, same (2 limits) | `-f`, `-F`, `--retry`, `--pid`, `-s`, `-z`, size suffixes (`2K`); ends over 1 MiB (an error); reads files from the start, not the end; over 64 `-n` or `-c` counts, or 1024 files; a bad option is reported before a bad count |
| `paste` | declared in `commands.recipe` (LN-198): files side by side (`-` shares standard input), `-s`, `-d LIST` with `\n \t \\ \0` escapes, `--serial`, `--delimiters=`; missing files, folders; long option prefixes, `--help`, `--version` | 19, same (1 a limit) | `-z`; more than 32 files side by side (each holds a chunk of static memory) or 1024 with `-s` |
| `sum` | declared in `commands.recipe` (LN-198): BSD's sum (`-r`, the default) and System V's (`-s`, `--sysv`), the last one counting, in GNU's columns; `--help`, `--version`; files, `-`, standard input; missing files, folders | 15, same | |
| `cksum` | declared in `commands.recipe` (LN-198): POSIX's CRC and the size, GNU's default; files, `-`, standard input; missing files, folders; `--help`, `--version`; GNU's usage errors; up to 1024 files of 4096 bytes a name (LN-1859) | 10, same | `-a` (other digests), `--tag`, `--untagged`, `-l`, `-c` |
| `tac` | declared in `commands.recipe` (LN-198): files, `-`, standard input; `-b`, `-s SEP` (any bytes up to 4096, the last one given winning; overlapping copies matched from the end as GNU does; empty means the whole input); `--before`, `--separator[=SEP]`; `--help`, `--version`; options anywhere before `--`; missing files, folders (GNU's "read error: Invalid argument"), unreadable files | 31, same (2 limits) | `-r` (regular expressions, not declared yet: an invalid option); inputs over 16 MiB (each is read whole into static memory: no seeking, LN-183) |
| `comm` | declared in `commands.recipe` (LN-198): `-1 -2 -3` and combinations; `--output-delimiter` (empty means a byte 0; a second, different one is GNU's error; at most 16, of 4096 bytes); `--total`; GNU's default order check ("file N is not in sorted order", then exit 1), `--check-order`, `--nocheck-order`; `-`; missing and extra operands; missing files, folders; `--help` and `--version` | 45, same (1 a limit) | `-z`; lines over 64 KiB (static memory) |
| `join` | declared in `commands.recipe` (LN-198): blank-separated fields, `-t CHAR` (`''`, `'\0'`), `-1`, `-2`, `-j`, `-a`, `-v`, `-e`; every line of a key's group paired with every line of the other file's group; GNU's order check (default, `--check-order`, `--nocheck-order`); operand, field number, tab, and filler errors (two join fields that differ named in GNU's order); missing files, folders | 59, same (2 limits) | `-o`, `-i`, `-z`, `--header`, the older `-j1 F` form (read as `-j 1`); with `-1`, `-2`, and `-j` all given and differing, the message may name another pair than GNU's; option values over 4096 bytes (`-e` excepted), an option given over 32 times (`-e`: 16); lines over 64 KiB; one key's lines over 1 MiB or 16384 lines in one file (static memory) |
| `expand` | declared in `commands.recipe` (LN-198): `-t N`, `-tN`, `--tabs=N`, older `-N`; lists `-t 4,8` (commas or blanks, several `-t` add up), `/N`, `+N`; `-i` (`--initial`); backspace columns; files as one stream; GNU's tab-list errors (0, not ascending, bad characters, misplaced or doubled `/` and `+`, too large); missing files, folders; `--help` and `--version` | 40, same | stops over 18 digits or more than 1024 stops (an error); more than 128 lists of stops, a list over 4096 bytes, or more than 1024 files (an error); columns count bytes (no UTF-8) |
| `unexpand` | `-a` (`--all`), `-t LIST` (implies `-a`), `--first-only`, older `-N` and `-N,M`; GNU's algorithm (held blanks, one blank before a stop, backspace, blanks past the last stop left alone); files as one stream; the same tab errors; missing files, folders | 32, same | the same stop limits; columns count bytes |
| `od` | declared in `commands.recipe` (LN-198): default `-t o2`; `-t` with `d o u x` and sizes `1 2 4 8 C S I L`, `c`, `a`, the `z` suffix; the traditional `-a -b -c -d -i -l -o -s -x` (and `-B -D -h -H -I -L -O -X`), mixed with `-t` in command-line order; several formats lined up as GNU does; `-A d\|o\|x\|n`; `*` for repeated blocks, `-v`; `-w[N]`, `--width[=N]` with GNU's bad-width warning; odd trailing bytes; files as one stream; GNU's type, radix, width, and usage errors; `--help`, `--version`; missing files, folders (and GNU's repeat of a block after a read failure) | 61, same (1 a limit) | `-j`, `-N`, `-S`, floating point (`-f`, `-t f`), `--endian`, `--traditional`, offset operands (`od FILE +8`), all refused; lines over 65536 bytes (`-w`, static memory); at most 1024 files, 65 `-t` values and letters, 16 `-A` or `-w`, 1024 bytes a `-t` value |
| `base64` | declared in `commands.recipe` (LN-198): encode with `-w N` / `--wrap` (default 76; 0: one line), read as GNU reads it; `-d` (newlines skipped; the bytes before a bad group written, then "invalid input", as GNU's `decode_4` does); `-i`; one file at most; missing files, folders | 44, same | |
| `base32` | declared in `commands.recipe` (LN-198): the same, with GNU's `decode_8` rules | 15, same | |
| `md5sum` | declared in `commands.recipe` (LN-198, `digest_command`, shared by the six SHA and MD5 tools): streaming MD5 (any length); "HASH  NAME", `-b`/`-t`, `--tag`, `-z`; names with `\`, a newline, or a carriage return escaped; `-c` with OK, FAILED, "FAILED open or read", standard, reversed, and tagged lines, escaped names, a carriage return before the newline, `#` comments, `--quiet`, `--status`, `-w`, `--strict`, `--ignore-missing`, and GNU's closing warnings and option-mix errors; missing files, folders; `--help`, `--version`; up to 1024 files of 4096 bytes a name (LN-1859) | 50, same (1 a limit) | checklist lines over 64 KiB (static memory) |
| `sha1sum` | declared in `commands.recipe` (LN-198): as `md5sum`, with SHA-1 | 7, same | as `md5sum` |
| `sha256sum` | declared in `commands.recipe` (LN-198): as `md5sum`, with SHA-256 | 7, same | as `md5sum` |
| `factor` | declared in `commands.recipe` (LN-198): numbers as arguments or on standard input; `+`, spaces, leading zeros; 0 and 1; `-h` (`--exponents`); trial division, then Miller-Rabin and Pollard's rho in 64 bits (a product modulo N by doubling and adding; no recursion: a stack of cofactors); bad, empty, and negative numbers; options anywhere, `--help`, `--version` | 22, same (1 a limit) | numbers over 2^62 - 1 (no wide multiplication, LN-406), over 16384 arguments or 256 bytes each |
| `split` | declared in `commands.recipe` (LN-198): `-l N`, `-b N` with GNU's size suffixes (`b`, `K`, `KB`, `KiB`, ... `Q`; a suffix alone, `-b K`; huge values held), older `-N`, `-a N`, `-d`, `-x`, `--additional-suffix`, long options and their prefixes; `[FILE [PREFIX]]` and `-`; suffixes that grow as GNU's do (`xyz`, then `xzaaa`; `x89`, then `x9000`); "output file suffixes exhausted"; `-e`, `-u` (no effect here, as in GNU); GNU's number, suffix-length, operand, and option errors; files that can't be opened, read, or created | 60, same (1 a limit) | `-C`, `-n`, `-t`, `--filter`, `--verbose`, a start for `--numeric-suffixes`/`--hex-suffixes` (refused); suffixes, names, and option values over 4096 bytes, and one option or `-N` more than 16 times (static memory) |
| `sort` | declared in `commands.recipe` (LN-198): in memory, by bytes (the C locale) or by keys: `-k POS1[,POS2]` (`F[.C]` with `b`, `n`, `r` per key; up to 64 keys) with GNU's key rules (each field keeps the blanks before it, keys without orderings take the option letters', equal keys fall back to the whole line); `-n`, `-r`, `-u`, `-s`, `-b`, `-t SEP` (and `'\0'`); `-o FILE` (opened after reading, so it may be an input; GNU's write errors); long options and their prefixes; files, `-`, a last line without a newline; GNU's key, tab, option, and file errors, all with exit status 2; `--help`, `--version` | 69, same (2 limits) | input over 16 MiB or 1_048_576 lines (static memory: see below); `-c`, `-m`, `-d`, `-f`, `-g`, `-h`, `-i`, `-M`, `-R`, `-V`, `-z`, `-S`, `-T`, `--parallel`, `--files0-from` (refused); more than 16 `-t` or 16 `-o`, or 1024 files |
| `sha224sum` | declared in `commands.recipe` (LN-198): as `md5sum`, with SHA-224 | 45, same | as `md5sum` |
| `sha384sum` | declared in `commands.recipe` (LN-198): as `md5sum`, with SHA-384 (64-bit words: `bits64`, wrapping operations) | 45, same | as `md5sum` |
| `sha512sum` | declared in `commands.recipe` (LN-198): as `md5sum`, with SHA-512 | 48, same | as `md5sum` |
| `b2sum` | as `md5sum`, with BLAKE2b (RFC 7693); `-l N` (`-lN`, `--length`; 0 is 512; GNU's errors in GNU's order: not a multiple of 8, over 512, too large, invalid); `--tag` as `BLAKE2b-N (NAME) = ...` when shorter; `-c` lines of any even length up to 128 hex digits, and tagged lengths read as `strtoumax` reads them | 87, same | as `md5sum` |
| `basenc` | declared in `commands.recipe` (LN-198): `--base64`, `--base64url`, `--base32`, `--base32hex`, `--base16`, `--base2msbf`, `--base2lsbf`, `--z85` (the last wins; none: "missing encoding type"); `-d` with GNU's partial output and its block effects (base64url fails a 5600-character block holding `+` or `/`; z85 drops a last block that isn't whole groups); `-i`; `-w N` (`--wrap`); one file at most; ambiguous `--base` prefixes; missing files, folders | 156, same | |
| `tsort` | declared in `commands.recipe` (LN-198): pairs of tokens (blanks, newlines) from FILE, `-`, or standard input; GNU's order exactly (tsort.c's balanced tree, tokens with no predecessor queued in tree order); loops reported on standard error and broken, the order still written, exit 1; self-pairs, duplicates; a byte 0 ends a token, as in GNU; odd tokens, extra operands, missing files, folders; `--help`, `--version`; FILE's name up to 4096 bytes (LN-1859) | 41, same (3 limits) | more than 262144 distinct tokens, 16 MiB of token bytes, or 524288 pairs (static memory) |
| `fmt` | declared in `commands.recipe` (LN-198): GNU's fmt.c exactly: width 75 (`-w N`, `-wN`, `--width`, `-N` first), `--help`, `--version`, goal 93% (`-g`), its line costs, sentence ends and two spaces, indents and tabs, paragraphs over 1000 words or 5000 bytes written in parts as GNU's are; `-c`, `-t`, `-s`, `-u`, `-p STRING`, long forms and prefixes; files, `-`; GNU's width errors, the late `-N` error, missing files, folders | 103, same (2 limits) | indents or blank runs over 1000000 columns (an error, before the costs overflow); more than 1024 files; a width or goal over 4096 bytes; columns count bytes (LN-170) |
| `pr` | declared in `commands.recipe` (LN-198): one column: 66-line pages, a 5-line header and trailer, the last page padded; form feeds (one right after a full page dropped); `-t`, `-T`, `-l N` (10 or fewer implies `-t`), `-w N`, `-h`, `-D` with fixed text, `-n[SEP[DIGITS]]`, `-N`, `-o`, `-d`, `-f`/`-F`, `-r`, `-v`, `-c`, long options and prefixes; `--help`, `--version`; GNU's `+FIRST_PAGE` operand errors; number and option errors; missing files, folders; up to 1024 files of 4096 bytes, each of `-n`, `-l`, `-w`, `-N`, `-o` up to 16 times | 95, same (2 limits) | the header's date: no clock or file times (LN-175, LN-172), so a header needs `-D` with no time conversion, else an error at the first header; columns (`-COLUMN`, `-a`, `-b`, `-m`, `-s`, `-S`, `-J`), `-e`, `-i`, `-W`, page ranges (refused) |
| `numfmt` | declared in `commands.recipe` (LN-198): `--to=si\|iec\|iec-i\|none`, `--from=si\|iec\|iec-i\|auto\|none` (`K` to `Q`); `--round` (all five); `--suffix`; `--padding` (negative: on the right; GNU's automatic padding); `--from-unit`, `--to-unit`; `--field` (cut's lists, `-`), `-d`, `--header[=N]`, `--invalid`, `-z`, `--grouping` (no effect in the C locale); arguments or lines of standard input; GNU's `long double` steps repeated exactly in whole numbers, so whole numbers past 64 bits and up to 999Q come out as GNU writes them; GNU's errors, exit status 2 for a number it can't convert | 167, same (5 limits) | decimal input (`1.5`, `1.5K`, LN-182: refused), `--format`, `--debug`; lines over 1 MiB, more than 1024 field ranges (static memory); blanks after a last field with `--from`, where GNU reads past the field; more than 1024 NUMBERs or one over 4096 bytes; option values other than `--to`, `--from`, `--round`, and `--invalid` are checked after the whole line is read |
| `expr` | `+ - * / %` on whole numbers, comparisons (as numbers of any length, else bytes), `\|` and `&` with GNU's null rules and unevaluated sides (`1 \| 1 / 0`), parentheses, `length`, `substr`, `index`, `+ TOKEN`, `--`; `:` and `match` (POSIX basic regular expressions compiled while running, LN-1836: anchored, the first group's text or the length matched, back-references, GNU's messages for malformed patterns); GNU's precedence, messages, and exit statuses 0 to 3 | 214, same (15 limits) | GNU's regex extensions (`\+`, `\?`, `\|`, `\w`, `a**`, `\{,n\}`, a `\}` alone, `[z-a]`), more than 9 groups, intervals above 255, bytes beyond 7-bit ASCII in a pattern, a back-reference search over 1048576 steps (refused, exit 3); arithmetic beyond 18 digits; over 16384 nested parts or 4 MiB of strings (static memory) |
| `test` | `-n`, `-z`, a string, `=`, `==`, `!=`; `-eq -ne -lt -le -gt -ge` on whole numbers of any length, `-l`; `!`, `-a`, `-o`, parentheses; GNU's rules for one to four arguments and its grammar beyond; GNU's messages (GNU 9.4 has no `<` or `>`) | 90, same (4 limits) | file tests (`-e -f -d -r -w -x -s -L` ...), `-nt`, `-ot`, `-ef`, `-t` (file metadata, LN-172: refused with exit 2 where GNU would look at the file); over 16384 deep |
| `[` | as `test` (`bracket.lane`, which imports `test`'s evaluation), with GNU's "missing ']'" | 15, same | as `test` |
| `printf` | `%d %i %o %u %x %X %c %s %b %%`; flags `- + space # 0` (and `'`, `I`); widths and precisions, `*` too; every format escape (`\\ \" \a \b \c \e \f \n \r \t \v \NNN \xHH`, `\u`/`\U` as GNU writes them in the C locale), `%b`'s `\0NNN` and `\c`; the format reused while arguments remain; missing arguments; numbers as `strtoimax` reads them (`'c`, `0x`, `010`, signs, blanks), negative ones unsigned modulo 2^64; GNU's warnings and errors | 90, same | floating point (`%f %e %g %a`, LN-182) and `%q`, refused before any output |
| `grep` | not a coreutil (GNU grep), the first user of patterns compiled while running (LN-1836); declared in `grep.recipe` (LN-198): PATTERNS or `-e` (newlines separate patterns, up to 8), `-G`, `-E`, `-F` (conflicting ones refused as GNU's), `-i` and `-y` (a pattern compiled ignoring case, back-references too), `--no-ignore-case`, `-x`, `-w`, `-o`, `-v`, `-n`, `-m NUM`, `-c`, `-l`, `-L`, `-q`, `-s`, `-h`, `-H`; files, `-`, standard input; back-references; binary files as GNU's "binary file matches" (from the first 64 KiB chunk with a 0 byte, which ends lines there; GNU's buffers are larger); GNU's messages for malformed patterns; exit statuses 0, 1, 2 | 155, same (11 limits; 4 of them GNU's usage messages, which a declared command doesn't write yet, LN-2081) | context (`-A`, `-B`, `-C`), `-r`, `-z`, `-f` and the rest (refused as "not supported yet", exit 2, LN-1838); GNU's regex extensions and an extended `{` or `)` as a character (refused, exit 2); lines over 65536 bytes, more than 8 patterns (static memory) |
| `sed` | not a coreutil (GNU sed), a minimal one on patterns compiled while running (LN-1838); declared in `sed.recipe` (LN-198): `-n`, `-e` (up to 8), `-E` and `-r`; the script's commands `s/RE/REPLACEMENT/FLAGS` (flags `g`, a number, `p`, `I`; `&`, `\1` to `\9` and `\n` in the replacement; any delimiter; an empty pattern is the last one used), `p`, `d`, `q`, `=`, `N`, `#`; addresses: a line number, `$`, `/RE/` and `\cREc` (with `I`), two for a range, `0,/RE/`, `!`; `\n` in a pattern, `.` matching a newline after `N`; GNU's rule after an empty match; a last line without a newline; files, `-`, standard input; GNU's messages for a script it refuses; exit statuses 0, 1, 2 | 80, same (11 limits) | blocks, branches, the hold space, `a i c y l n D P r w` and the rest, the `s` flags `w e M`, `first~step` and `addr,+N`, `-i -s -z -f` and the rest (refused as "not supported yet", exit 1, LN-2089); GNU's usage text (LN-2081); GNU's regex extensions and case conversions; lines over 65536 bytes, more than 64 commands or 8 patterns (static memory) |
| `csplit` | patterns compiled while running (LN-1836); declared in `csplit.recipe` (LN-198): FILE or `-`; patterns: a line number, `/RE/` and `%RE%` with an offset, `{N}` and `{*}`, searched from where GNU's search goes on; `-f PREFIX`, `-n DIGITS`, `-k`, `-s` and `-q`, `-z`; the sizes of the pieces, the last one too, before GNU's message on a failure; GNU's warnings and messages, "input disappeared" too; exit statuses 0, 1 | 96, same (3 limits) | `-b FORMAT` and `--suppress-matched` (refused as "not supported yet", exit 1, LN-2180); GNU's regex extensions (`\+`, `\/`, ...); over 16 MiB or 1048576 lines of input, more than 65536 pieces or 8 regular expressions (static memory); numbers over 18 digits (an invalid pattern) |

Forty tools declare their command lines in `commands.recipe` (LN-185,
LN-198), and have `--help` and `--version` from them, except `echo`,
which reads no options (`options none;`). Six still read their words
with `argument_count()` and `argument(k)`, and `--help` and `--version`
are missing from them: `printf`, `test`, and `[` take any number of
words of any length (LN-2159); `unexpand` keeps `-t` and the older `-N`
in one ordered list (LN-2157); `b2sum` checks `-l` as it reads it
(LN-2147); and `expr` (LN-2120).
`grep`, `sed` and `csplit` declare their command lines in their own recipes.
A documented limit
(`limit` cases in `compare.sh`) ends with a clear message on standard
error and the tool's exit status for an error, as GNU's gives it (1;
2 for `sort`, `test` and `grep`, 3 for `expr`), never a wrong result.

**`sort`'s static-memory limit.** Lane has no heap (R5), so `sort` holds
all its input at once in static memory: 16 MiB of bytes (16_777_216,
with the newline added to a last line that lacks one) and 1_048_576
lines, about 40 MiB with its line tables (`TEXT_LIMIT__COUNT_I` and
`LINE_LIMIT__COUNT_I` in `sort.lane`). Beyond either, it writes nothing,
says which limit was passed ("the input is longer than 16777216 bytes,
the most this sort holds (a static memory limit)"), and exits 2. GNU's
sort has no such limit: when its input outgrows memory it sorts runs
into temporary files and merges them. That external merge sort is the
next step, once Lane has temporary files (LN-181) and a way to give a
tool more static memory than it declares (LN-184). Inside the limit,
`sort` is a bottom-up merge sort with no recursion, stable, so `-u`
keeps the first of equal lines as GNU's does; 700_000 lines take about
5 s natively.

Error messages are GNU's in the C locale, with GNU's quoting:
`cat: 'a b': No such file or directory` (quoted only when needed),
`head: cannot open 'x' for reading: ...` (always quoted). Names with
control bytes or bytes beyond ASCII are written as they are; GNU writes
them as escapes (`$'\302\240'`). Two known differences from GNU 9.4,
kept out of the cases so far: GNU's `quotef` also quotes names holding
`:`, `=`, or `^`, and names starting with `~` or `#` (`cat: 'a:b': ...`),
where `write_name` quotes `~` and `#` anywhere and never the other three;
and `md5sum -c` (with every digest tool) decides between standard and
reversed lines per checklist, where GNU decides once per run.
`printf`, `seq`, `expr`, and `test` quote their arguments as GNU's
`quote` does, with C's escapes (`'it\'s'`, `\377`): `write_quoted`.

## Layout

- `lane.bakery`: the project root.
- `commands.recipe`: the command lines declared so far (LN-198): each
  tool's options and operands, with its `--help` and `--version` where it
  has options; a tool that declares one takes its parsed record as its main
  procedure's parameter, as `head.lane` does.
- `coreutils.recipe`: the records, choices, and outcomes the tools use
  (`escape` for `echo -e`, `counts` for `wc`, `unescaped` and
  `set_bytes` for `tr`, `cut_list` for `cut`, `sort_key` and
  `parsed_key` for `sort`, `join_step` for `join`, `od_formats` for
  `od`, `option_match` and `argument_kind` for every tool's options,
  ...).
- `common/bytes`: `DASH__BYTE` (standard input's name), comparing
  argument bytes with text or other bytes, parsing whole numbers from
  bytes, and path parts (GNU's `last_component`).
- `common/report`: GNU's messages and quoting on standard error (files
  that can't be opened or read, invalid options, missing arguments,
  extra operands), and GNU's `quote` with C's escapes (`write_quoted`).
- `common/options`: GNU's long options (`--name`, `--name=value`,
  `--name value`, shortened names, found as an `option_match` outcome;
  a whole name wins over the longer names it starts, as in glibc:
  `--base64` and `--base64url`), what kind an argument is
  (`argument_kind`), and their errors.
- `common/checksums`: POSIX's CRC (`cksum`) and BSD's and System V's
  sums (`sum`).
- `common/digests`: MD5, SHA-1, SHA-224, SHA-256 (32-bit words),
  SHA-384, SHA-512, and BLAKE2b (64-bit words, `bits64`), a chunk at a
  time (a part block carried between chunks); `common/sums`: what the
  eight digest tools share, `-c` and `b2sum -l` included.
- `common/encodings`: every encoding of `basenc` (base64 and base32 are
  two of them), encoding and decoding as GNU's `basenc` does, through a
  table built from each alphabet, and checking the `-w` values and the
  operands of the three tools' declared command lines.
- `common/expressions`: GNU's comparison of whole numbers of any length
  (`strintcmp`) and a number's decimal digits, for `expr` and `test`.
- `common/formats`: C's printf fields (a sign or prefix, zeros, digits,
  padding) and digits in base 8, 10, or 16 up to 2^64 - 1, for `printf`
  and `seq -f`.
- `common/tabs`: tab stops for `expand` and `unexpand` (GNU's
  `expand-common.c`).
- `common/lines`: byte order as `memcmp` gives it, and finding a
  newline, for `comm` and `join`.
- `status.recipe`: each tool's status, a choice (`head_status`, with
  `SUCCESS__HEAD_STATUS` and `FAILED__HEAD_STATUS`), and its encoding to
  GNU's exit codes (`encoding head_status exit_code {
  SUCCESS__HEAD_STATUS := 0, FAILED__HEAD_STATUS := 1, }`, R122). `true`
  and `echo` can't fail, `false` always does, and `sort` fails with 2,
  as GNU's does.
- One `.lane` file per tool, each starting at a procedure named after the
  tool that gives its status: `procedure head__head_status(void)` (LN-260),
  named in the tool's `program` block in `lane.bakery`, so `compare.sh`
  builds each tool with no `--main`. One program per file (LN-665):
  `[`, which no file can be named, is `bracket.lane` (program `bracket`,
  start `bracket__test_status`), which imports `evaluated__test_status`
  from `test` (`test.liner`); the build names its executable `[`. A
  helper that can fail gives its status back (`procedure
  copied__cat_status(...)`), and `maximum` combines two, since each
  status that is combined is an `ordered choice`, listed best to worst
  (`status.recipe`, LN-300).
- `tests/compare.sh`: the comparison with GNU.

## Build and test

```
lane build cat.lane --main cat__cat_status --target linux-x86-64 -o build/linux/cat
lane run cat.lane --main cat__cat_status -- a.txt -   # the VM, on any system
bash tests/compare.sh                          # on Linux, or in WSL
bash tests/compare.sh -v tr cut                # only some tools, each case
```

`compare.sh` builds every tool for Linux (with `LANE`, by default stage
0's release build beside this folder in the Lane monorepo, `lane.exe` from
WSL, else `lane` on the `PATH`), makes its fixtures in a temporary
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
| **UTF-8 and multibyte text** (LN-170) (text is 7-bit ASCII; tools now see bytes) | `wc -m`, `wc -L`, `cut -c`, `fold`, `expand`, and `unexpand` by character (they count bytes now), `fmt`, `tr` classes beyond ASCII, `sort`/`uniq` by character, `printf %ls`, every tool's quoting of non-ASCII names (`fmt` counts bytes) |
| **Directories** (LN-171): listing, walking, creating, removing | `ls`, `du`, `mkdir`, `rmdir`, `rm -r`, `cp -r`, `mv`, `install`, `find`-like options of others |
| **File metadata** (LN-172) (`stat`: type, size, times, owner, links, inode) | `ls -l`, `stat`, `du`, `df`, `test`/`[` file tests and `-t`, `wc` (a redirected regular file's width), `cp -p`, `touch`, `cat` ("input file is output file"), `tail -f`, `pr` (a file's date in its header) |
| **File modes, links, renaming, removing** (LN-173) (writing, creating, and appending to named files now exist) | `cp`, `mv`, `dd`, `install`, `ln`, `link`, `truncate`, `shred`, `rm`, `unlink` |
| **Permissions and ownership** (LN-174) (`chmod`, `chown`, `umask`, ids) | `chmod`, `chown`, `chgrp`, `id`, `whoami`, `groups`, `install`, `mkdir -m` |
| **Time** (LN-175) (clock, time zones, formatting, sleeping) | `date`, `touch`, `sleep`, `timeout`, `ls -l`, `stat`, `uptime`, `pr` (headers) |
| **Signals** (LN-176) (handling, sending, the default actions) | `kill`, `timeout`, `nohup`, `trap`-like cleanup in `sort`/`split`; `yes` relies on the default `SIGPIPE` action today |
| **Environment** (LN-177) (variables, running other programs) | `env`, `printenv`, `nice`, `nohup`, `timeout`, `chroot`, `stdbuf`, `split --filter`, `pwd -L` (`PWD`), `POSIXLY_CORRECT` everywhere |
| **Changing the current folder** (LN-178) (`chdir`) and resolving paths (reading the current folder now exists) | `realpath`, `readlink -f`, `env -C` |
| **Locales** (LN-179) (messages, collation, number formats) | `sort`, `uniq`, `comm`, `join`, `ls` (order), `numfmt --grouping`, `printf` (`%'d`), every tool's messages outside the C locale |
| **Regular expressions** (LN-180) | `csplit`, `nl -b p`, `tac -r`, `ptx` (`expr :` and `match` are built, LN-1836) |
| **Large-input sorting** (LN-181) (temporary files, merging beyond static memory) | `sort` over 16 MiB (it sorts in memory now), `tsort` beyond its static limits, `shuf` |
| **Decimal numbers** (LN-182) (fixed point or floats; Lane has `_q` and `_f` planned) | `seq` with fractions, `printf %f %e %g %a`, `numfmt` with fractions (`1.5K` as input), `sleep 0.5`, `timeout 1.5`, `sort -g`, `od -f` |
| **Seeking and positioned reads** (LN-183) (`lseek`, `pread`) | `tail` (reads a whole file today, and keeps its end in a 1 MiB ring), `tac` (reads each input whole, up to 16 MiB), `od -j`, `dd skip=`, `truncate`, `split -n` |
| **Larger or growable static buffers** (LN-184) (a held line, field, or set is limited to what a tool declares; R5 forbids a heap) | `uniq`, `comm`, `join` (lines over 64 KiB), `cut -f` (first fields over 64 KiB), `fold` (widths over 64 KiB), `tail` (ends over 1 MiB), `paste` (over 32 files side by side), `tac` and `sort` (inputs over 16 MiB), `join` (a key's lines over 1 MiB), `tsort` (tokens, pairs) |
| **Wide multiplication** (LN-406) (a 128-bit product, or a product modulo N) | `factor` beyond 2^62 - 1; `numfmt` repeats C's `long double` on 16-bit limbs |
| **Unsigned and wide 64-bit arithmetic** (LN-459) (`bits64` has no comparison or division) | `printf %u`/`%x` and `od` write 64-bit values through two 32-bit halves; `numfmt`'s soft-float layer |
| **Whole numbers beyond 64 bits** (GNU uses arbitrary precision) | `expr` arithmetic beyond 18 digits (comparisons take any length) |
| **A shared line reader or buffered writer** (LN-400) (a procedure can't fill its caller's buffer) | every tool that reads lines writes its own loop; `comm` and `join` read two inputs as a state machine, `pr` and `fmt` their bytes; `tsort` inserts into its tree inline |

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
3. **Every use of a `byte_chunk` repeated its size.** (LN-165) Fixed:
   `argument(k)` is a view of the argument's exact bytes, and a read gives
   `data__byte` with `size__count_i` (LN-246), so a read is
   `read__read_result.data__byte[first for read__read_result.size__count_i]`.
4. **Each `write_file` is an outcome to handle (R38).** (LN-061) Ten lines of `on`
   per write in `tee`, where most callers only want to stop or report.
   That is the rule working, but a guard form for outcomes, like the one
   for nulls (R91: `leave ... if x is null;`), would keep the failure
   arm visible and short: `leave context_x if w is FAILED__WRITE_RESULT;`.
5. **A record named `..._Set` reads as a collection (R89).** (LN-093)
   `record byte_set {...}` with `first__byte_set` gives L0821 and L0807,
   whose messages never name the clash with the collection suffix
   (`tr` renamed it `set_bytes`). Suggested fix: refuse a record type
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
10. **A procedure can't fill its caller's buffer.** (LN-400) Parameters
    are read-only (R37), so a line reader or a buffered writer can't be a
    helper: `sort`'s first `buffered__count_i(..., buffer__byte[], ...)`
    compiled and wrote zeros, and returning a reader record copies its
    64 KiB chunk on every line (the in-place rule covers collections
    only). `comm` and `join` read two inputs inline, as a state machine;
    `md5sum -c` copies `uniq`'s line loop. Suggested fix: the in-place
    rule for `x := x.f(...)` on user procedures, or library streams.
11. **A guard doesn't prove its own statement's value.** (LN-401)
    `return FAILED__PARSED_KEY(..., at__count_i + unsupported__count_i_n)
    if unsupported__count_i_n is not null;` is L0815. Suggested fix: the
    guard proves its condition inside the statement it ends.
12. **Case-insensitive clashes don't name the other side.** (LN-402)
    `function key_limit__count_i` clashes with `constant
    KEY_LIMIT__COUNT_I`, `procedure parsed__parsed_tabs` with the member
    `PARSED__PARSED_TABS`; L0604 says only "already declared". Suggested
    fix: name the other declaration and its line.
13. **A fill value in a procedure is a number in an expression.**
    (LN-403) `{ all 0x20 }` is accepted at module level, L0851 in a
    procedure. Suggested fix: a fill is part of its declaration.
14. **Payload names are shared by an outcome's members.** (LN-404)
    `split` couldn't give two members the same `overflowed__flag`
    (L0829), though each is read only in its own arm.
15. **Natively, a text literal isn't bytes.** (LN-405) Passing `""` to a
    `name__byte[]` parameter runs on the VM but is L0701 natively, so an
    empty byte view is `DASH__BYTE[first for 0]`.
16. **No wide multiplication.** (LN-406) `(a * b) mod m` near 2^62 needs
    a 62-step loop, and `factor` stops at 2^62 - 1. Suggested fix: a
    `product_mod` built-in with a 128-bit intermediate.
17. **A call giving a choice can't be compared.** (LN-407)
    `order__byte_order(a, b) == SAME__BYTE_ORDER` is L0810 ("can't
    compare a `byte_order` choice with a `byte_order` choice"); a
    constant holding the result compares fine.
18. **Natively, a nullable proven present can't be stored.** (LN-408)
    `constant SIDE__COUNT_I := read__count_i_n;` inside `if read__count_i_n
    is not null` passes `lane check` and the VM, but is L0701 natively.
19. **Long-option names are written twice.** (LN-409) A text of names
    for `common::options` and a table of choice members (or letters) in
    the same order, with nothing to check they agree. Suggested fix: a
    text encoding of a choice, `encoding sum_option long_name { ...
    }`.
20. **The VM stops on a fill of an empty view.** (LN-410)
    `data__byte[first + AT__COUNT_I for width__count_i] := { all 0x0 };`
    with a width of 0 is L1010 on `lane run` ("cannot store a bit
    pattern where a array is held"), but fine natively; `od` pads only
    when there is padding.
21. **Every text literal has holes.** (LN-450) Z85's alphabet,
    `"...()[]{}@%$#"`, is L0115 ("an empty hole"), so `common/encodings`
    writes `{{}}` in a constant that is data, not output.
22. **A constant can't follow statements.** (LN-451)
    `constant GOT__COUNT_I := decoded.count__count_i;` after a call is
    L0627, so a `variable ... range 0 to 5;` is declared at the top and
    assigned later (R97, R112).
23. **Natively, a function's returns must have one form.** (LN-452)
    `return B__TEXT if sized__flag; return A__TEXT;` (texts of two
    lengths) and `return 0x00;` beside a byte run on the VM but are
    L0701 in `lane build`; `common/sums` keeps one long-options text for
    every digest tool, `numfmt` writes `to_byte(0)`.
24. **R117 leaves most break points open.** (LN-453) About 600 of the
    fourth chunk's lines were broken by hand to fit 90 columns, in
    signatures, views, `:=`, indices, and argument lists, where R117
    says nothing; every author breaks them differently.
25. **An exhaustive `on` forces dead arms.** (LN-454) `fmt`'s
    `refused_width__fmt_status` must handle `WIDTH__PARSED_WIDTH`, which
    never reaches it.
26. **`xor` on a flag field passes `lane check`.** (LN-455)
    `read__test_value.value__flag xor negate__flag` checks clean, then
    stops `lane run` with L1010; `test` writes `!=`.
27. **Recursive grammars become stack machines.** (LN-456) `expr`'s
    eight recursive functions and `test`'s five became explicit stacks of
    about 230 and 130 lines (R5), the hardest new code to review.
28. **A null guard is dropped in a whole context.** (LN-457) A guard
    before a context that reads the nullable, then assigns it, gives
    L0815 at the read, though the context never restarts.
29. **`range ?` can't bound a counter started on an `or`.** (LN-458)
    `seq` keeps one walking context per direction.
30. **No unsigned or wide 64-bit arithmetic.** (LN-459) `printf %u`
    of 2^64 - 1 is written from two 32-bit halves by long division, as
    `od`'s values are; `numfmt` repeats GNU's `long double` steps in a
    700-line soft-float layer.
31. **A view can't be chosen by a condition.** (LN-460) `numfmt` calls
    its number reader twice, once per arm, to pass one view or another.

## License

Copyright 2026 Fred Drury

Licensed under the [GNU General Public License, version 3 or later](LICENSE)
(GPL-3.0-or-later). This collection follows GNU coreutils, which is
Copyright the Free Software Foundation, Inc. and licensed GPL-3.0-or-later.
