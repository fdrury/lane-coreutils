#!/bin/bash
# Compare the Lane coreutils with GNU coreutils, case by case: the same
# arguments and the same standard input, then the standard output, the
# standard error, and the exit status must be identical.
#
# Run it on Linux (in WSL on Windows), from anywhere:
#   bash projects/coreutils/tests/compare.sh
# It builds every tool with `lane build --target linux-x86-64` first. LANE
# names the compiler (default: the release build of stage 0; from WSL that
# is `lane.exe`, which Windows runs). Set LANE_SKIP_BUILD=1 to reuse the
# executables in build/linux/. GNU's tools run with LC_ALL=C, so their
# messages and quoting are the C locale's.
#
# Prints one line per case that differs (and `-v` prints every case), then
# a summary; the exit status is 1 if any case differs. Naming tools
# (`compare.sh -v tr cut`) builds and compares only those.

set -u
here=$(cd "$(dirname "$0")/.." && pwd)
stage0="$here/../../language/stage0"
lane=${LANE:-$stage0/target/release/lane.exe}
[ -x "$lane" ] || lane="$stage0/target/release/lane"
# Published on its own, this folder has no stage 0 beside it: use the
# `lane` on the PATH (the compiler is in the `lane` repository).
[ -x "$lane" ] || lane=$(command -v lane || echo lane)
bin="$here/build/linux"
verbose=0
[ "${1:-}" = "-v" ] && { verbose=1; shift; }
export LC_ALL=C

tools="true false echo yes cat head wc basename dirname seq tee pwd tr uniq cut nl fold tail paste sum cksum tac comm join expand unexpand od base64 base32 md5sum sha1sum sha256sum factor split sort basenc pr sha224sum sha384sum sha512sum b2sum tsort fmt expr test [ printf numfmt grep sed csplit"
[ $# -gt 0 ] && tools="$*"

# The file each tool is written in: its own name, but `[`, which no file
# can be named, is bracket.lane (its program is `bracket`).
source_of() {
    if [ "$1" = "[" ]; then echo bracket; else echo "$1"; fi
}

# Whether the cases of tool $1 run: it is chosen, and written.
chosen() {
    [ -f "$here/$(source_of "$1").lane" ] || return 1
    case " $tools " in *" $1 "*) return 0 ;; esac
    return 1
}

if [ "${LANE_SKIP_BUILD:-0}" != 1 ]; then
    mkdir -p "$bin"
    # Relative paths: a Windows `lane.exe` sees this folder as its own.
    (cd "$here" && set -f && for t in $tools; do
        src=$(source_of "$t")
        [ -f "$src.lane" ] || continue
        # Each program's start is in its bakery block (R45, LN-527); the
        # executable takes the tool's name, `[` too.
        "$lane" build "$src.lane" --target linux-x86-64 -o "build/linux/$t" 2>/dev/null ||
            { echo "build failed: $t"; "$lane" build "$src.lane" --target linux-x86-64 -o "build/linux/$t"; exit 1; }
    done) || exit 1
    chmod +x "$bin"/* 2>/dev/null
fi

# The fixtures, in a fresh folder that every case runs in.
work=$(mktemp -d)
trap 'chmod -R u+rwx "$work"; rm -rf "$work"' EXIT
cd "$work" || exit 1
printf 'one two\nthree\n' > a.txt
printf 'x\0y \x80z\n\n\xff\xfe' > bytes.bin
printf 'no newline at the end' > partial.txt
: > empty.txt
printf 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl\n' > twelve.txt
printf '  lead\ttabs\v\fand\r\nspaces  \n\n' > spaces.txt
awk 'BEGIN { for (i = 0; i < 30000; i++) printf "line %d with some words in it\n", i }' > big.txt
head -c 70000 /dev/zero | tr '\0' 'x' > long_line.txt
cp a.txt 'with space.txt'
printf 'Apple\nbanana\nCHERRY\n[x]\nZ-z\n' > cases.txt
printf 'foo bar foobar\nbarfoo foo_x foo\n\nxyz abc-def\n' > words.txt
printf '1\n2\n3\n4\n5\n' > five.txt
printf 'hello world\nfoo bar foobar\n\nbaaac\nabc\n' > edit.txt
printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n' > csplit_ten.txt
printf 'a\nb\na\nc\na\n' > csplit_abc.txt
printf 'x\ny' > csplit_partial.txt
mkdir folder
printf 'secret\n' > locked.txt
chmod 000 locked.txt

pass=0
fail=0
failed=""

# run NAME STDIN-FILE TOOL ARGS...: GNU's tool by its name (so its messages
# start with it), then ours, with standard input from a pipe.
run() {
    local name=$1 input=$2 tool=$3
    shift 3
    chosen "$tool" || return 0
    local g_out g_err g_code o_out o_err o_code
    g_out=$(mktemp) g_err=$(mktemp) o_out=$(mktemp) o_err=$(mktemp)
    cat "$input" | env "$tool" "$@" > "$g_out" 2> "$g_err"
    g_code=$?
    cat "$input" | "$bin/$tool" "$@" > "$o_out" 2> "$o_err"
    o_code=$?
    if cmp -s "$g_out" "$o_out" && cmp -s "$g_err" "$o_err" && [ "$g_code" = "$o_code" ]; then
        pass=$((pass + 1))
        [ $verbose = 1 ] && echo "same    $name"
    else
        fail=$((fail + 1))
        failed="$failed $name"
        echo "DIFFERS $name: exit GNU $g_code, Lane $o_code"
        diff <(od -c "$g_out") <(od -c "$o_out") | head -6
        diff "$g_err" "$o_err" | head -6
    fi
    rm -f "$g_out" "$g_err" "$o_out" "$o_err"
}

# pipe NAME TOOL ARGS...: the tool's output into `head -n 5`, which stops
# reading; the tool must stop too, as GNU's does (killed by SIGPIPE).
pipe() {
    local name=$1 tool=$2
    shift 2
    chosen "$tool" || return 0
    local g o g_code o_code
    g=$(env "$tool" "$@" | head -n 5; echo "status ${PIPESTATUS[0]}")
    o=$("$bin/$tool" "$@" | head -n 5; echo "status ${PIPESTATUS[0]}")
    if [ "$g" = "$o" ]; then
        pass=$((pass + 1))
        [ $verbose = 1 ] && echo "same    $name"
    else
        fail=$((fail + 1))
        failed="$failed $name"
        echo "DIFFERS $name"
        diff <(echo "$g") <(echo "$o") | head -6
    fi
}

# scripted NAME TOOL SCRIPT: SCRIPT run by bash in a fresh folder inside
# the fixtures' folder (`../a.txt`), once with `$t` naming GNU's tool and
# once naming ours; standard output, standard error, and the exit status
# of the script must be the same. For what a tool leaves in files.
scripted() {
    local name=$1 tool=$2 script=$3
    chosen "$tool" || return 0
    local g_out g_err g_code o_out o_err o_code g_dir o_dir
    g_out=$(mktemp) g_err=$(mktemp) o_out=$(mktemp) o_err=$(mktemp)
    g_dir=$(mktemp -d -p "$work") o_dir=$(mktemp -d -p "$work")
    (cd "$g_dir" && t="env $tool" bash -c "$script") > "$g_out" 2> "$g_err"
    g_code=$?
    (cd "$o_dir" && t="$bin/$tool" bash -c "$script") > "$o_out" 2> "$o_err"
    o_code=$?
    if cmp -s "$g_out" "$o_out" && cmp -s "$g_err" "$o_err" && [ "$g_code" = "$o_code" ]; then
        pass=$((pass + 1))
        [ $verbose = 1 ] && echo "same    $name"
    else
        fail=$((fail + 1))
        failed="$failed $name"
        echo "DIFFERS $name: exit GNU $g_code, Lane $o_code"
        diff <(od -c "$g_out") <(od -c "$o_out") | head -6
        diff "$g_err" "$o_err" | head -6
    fi
    rm -rf "$g_out" "$g_err" "$o_out" "$o_err" "$g_dir" "$o_dir"
}

# limit NAME TEXT INPUT TOOL ARGS...: a documented limit of ours, where
# GNU has none: our tool must fail (exit status 1, or `limit_status`, as
# in `limit_status=2 limit ...` for sort) and say TEXT on standard error.
limit() {
    local name=$1 text=$2 input=$3 tool=$4
    shift 4
    chosen "$tool" || return 0
    local o_err o_code
    o_err=$(cat "$input" | "$bin/$tool" "$@" 2>&1 >/dev/null)
    o_code=$?
    if [ "$o_code" = "${limit_status:-1}" ] && [[ "$o_err" == *"$text"* ]]; then
        pass=$((pass + 1))
        [ $verbose = 1 ] && echo "same    $name (a documented limit)"
    else
        fail=$((fail + 1))
        failed="$failed $name"
        echo "DIFFERS $name: exit $o_code, standard error: $o_err"
    fi
}

none=empty.txt

run true            $none true
run true_args       $none true a --b
run false           $none false
run false_args      $none false x

run echo            $none echo hello world
run echo_none       $none echo
run echo_n          $none echo -n no newline
run echo_spaces     $none echo 'two  spaces ' '' end
run echo_bytes      $none echo $'caf\xc3\xa9' $'\xff'
run echo_e          $none echo -e 'tab\there\nnew\\\\line \x41\x4 \0101\101 \e[0m \q \x'
run echo_e_c        $none echo -e 'stop\c here' never
run echo_E          $none echo -E 'a\tb'
run echo_flags      $none echo -neE 'x\ty'
run echo_not_option $none echo -nx a
run echo_dashes     $none echo -- -n
run echo_n_later    $none echo a -n

pipe yes_default    yes
pipe yes_words      yes hello 'big world'
pipe yes_empty      yes ''
pipe yes_long       yes "$(head -c 9000 /dev/zero | tr '\0' y)"

run cat_file        $none cat a.txt
run cat_files       $none cat a.txt bytes.bin partial.txt empty.txt a.txt
run cat_stdin       a.txt cat
run cat_dash        bytes.bin cat a.txt - partial.txt
run cat_big         $none cat big.txt long_line.txt
run cat_big_stdin   big.txt cat
run cat_missing     $none cat a.txt missing.txt partial.txt
run cat_space_name  $none cat 'with space.txt' 'no such.txt'
run cat_folder      $none cat folder a.txt
run cat_locked      $none cat locked.txt
run cat_not_folder  $none cat a.txt/x
limit cat_many_files 'more than 1024 FILE' $none cat $(printf 'a.txt %.0s' $(seq 1025))
limit cat_long_name 'longer than 4096 bytes' $none cat "$(head -c 5000 /dev/zero | tr '\0' a)"

run head_default    $none head twelve.txt
run head_n          $none head -n 3 twelve.txt
run head_n_joined   $none head -n3 twelve.txt
run head_old        $none head -2 twelve.txt
run head_zero       $none head -n 0 twelve.txt
run head_more       $none head -n 100 a.txt
run head_files      $none head -n 2 a.txt twelve.txt partial.txt
run head_stdin      twelve.txt head -n 4
run head_dash       twelve.txt head -n 1 a.txt - a.txt
run head_bytes      $none head -n 2 bytes.bin
run head_big        $none head -n 25000 big.txt
run head_long_line  $none head -n 1 long_line.txt
run head_missing    $none head -n 1 missing.txt a.txt
run head_folder     $none head folder
run head_bad_number $none head -n abc a.txt
run head_no_number  $none head a.txt -n
run head_dashdash   $none head -n 1 -- a.txt
run head_option_after $none head a.txt -n 1 twelve.txt
run head_bad_option $none head -x a.txt
run head_bad_letters $none head -yz a.txt
run head_bad_long   $none head --bogus a.txt
run head_ambiguous  $none head --v a.txt
run head_quiet      $none head -q -n 1 a.txt twelve.txt
run head_verbose    $none head -v -n 1 a.txt
run head_last_wins  $none head -q -v -n 1 a.txt
run head_long       $none head --lines=2 twelve.txt
run head_long_apart $none head --lines 2 twelve.txt
run head_prefix     $none head --li=2 --sil a.txt twelve.txt
run head_cluster    $none head -qn1 a.txt twelve.txt
run head_long_arg   $none head --quiet=x a.txt

run wc_file         $none wc a.txt
run wc_lines        $none wc -l a.txt
run wc_words        $none wc -w spaces.txt
run wc_bytes        $none wc -c bytes.bin
run wc_two          $none wc -lw a.txt bytes.bin
run wc_files        $none wc a.txt bytes.bin partial.txt empty.txt spaces.txt
run wc_big          $none wc big.txt long_line.txt
run wc_stdin        a.txt wc
run wc_stdin_l      big.txt wc -l
run wc_dash         a.txt wc - a.txt
run wc_missing      $none wc missing.txt a.txt
run wc_only_missing $none wc missing.txt
run wc_folder       $none wc folder
run wc_bad_option   $none wc -x a.txt
run wc_option_after $none wc a.txt -l bytes.bin
run wc_dashdash     $none wc -c -- a.txt

run basename        $none basename /usr/lib/file.txt
run basename_suffix $none basename /usr/lib/file.txt .txt
run basename_whole  $none basename .txt .txt
run basename_slash  $none basename a/b/
run basename_root   $none basename /
run basename_roots  $none basename //
run basename_empty  $none basename ''
run basename_none   $none basename
run basename_extra  $none basename a b c
run basename_empty_suffix $none basename a.b ''
run basename_suffix_slash $none basename /x/a.txt .txt '' extra
limit basename_long 'longer than 4096 bytes' $none basename "$(head -c 5000 /dev/zero | tr '\0' a)"

run dirname         $none dirname /usr/lib/file.txt
run dirname_many    $none dirname a/b/ //x/ x//y a / // '' ./a ../b/
run dirname_none    $none dirname
limit dirname_long  'longer than 4096 bytes' $none dirname "$(head -c 5000 /dev/zero | tr '\0' a)"

run seq_last        $none seq 5
run seq_range       $none seq -2 3
run seq_step        $none seq 1 3 10
run seq_down        $none seq 5 -2 -4
run seq_empty       $none seq 3 1
run seq_zero        $none seq 0
run seq_big         $none seq 100000 100100
run seq_many        $none seq 20000
run seq_zero_step   $none seq 1 0 3
run seq_bad         $none seq a
run seq_extra       $none seq 1 2 3 4
run seq_none        $none seq
run seq_separator   $none seq -s, 1 5
run seq_sep_empty   $none seq -s '' 1 5
run seq_sep_long    $none seq -s ', ' 1 3
run seq_sep_bytes   $none seq -s $'\xc3\xa9\t' 1 3
run seq_sep_space   $none seq -s ' ' 5
run seq_sep_empty_range $none seq -s ', ' 3 1
run seq_sep_dash    $none seq -s -1 1 3
run seq_sep_attached $none seq -s: -w 8 10
run seq_sep_long_opt $none seq --separator=: 1 3
run seq_sep_long_next $none seq --sep '' 1 3
run seq_sep_long_empty $none seq --separator= 1 3
run seq_sep_missing $none seq -s
run seq_sep_long_missing $none seq --sep
run seq_width       $none seq -w 1 10
run seq_width_one   $none seq -w 10
run seq_width_negative $none seq -w -5 10
run seq_width_down  $none seq -w 5 -1 -3
run seq_width_zeros $none seq -w 007 9
run seq_width_plus  $none seq -w +7 10
run seq_width_last_plus $none seq -w 1 +010
run seq_width_neg_zeros $none seq -w -05 5
run seq_width_tens  $none seq -w -10 3 1
run seq_width_hundred $none seq -w -100 50 1
run seq_width_big   $none seq -w 999999999999999998 999999999999999999
run seq_width_long  $none seq --equal-width 8 10
run seq_width_short $none seq --e 8 10
run seq_width_value $none seq --equal-width=x 1
run seq_width_sep   $none seq -s, -w -3 3
run seq_negative_zero $none seq -0 2
run seq_negative_zeros $none seq -00 -1 -3
run seq_width_negative_zero $none seq -w -0 2
run seq_to_negative_zero $none seq -w 3 -1 -0
run seq_format_g    $none seq -f %g 1 3
run seq_format_e    $none seq -f %e 1 3
run seq_format_f    $none seq -f %f -2 1
run seq_format_upper $none seq -f '%E %%' 1000000 1000001
run seq_format_prefix $none seq -f 'x%%%gy%%' 1 2
run seq_format_long $none seq -f %Lf 1 2
run seq_format_grouping $none seq -f "%'g" 1234567 1234567
run seq_format_g_switch $none seq -f '%g' 999999 1000000
run seq_format_g_carry $none seq -f '%.5g' 999994 999995
run seq_format_negative_zero $none seq -f '%e' -0 -0
run seq_format_a    $none seq -f '%a' 1 3 40
# Each format on a few numbers: flags, widths, precisions, rounding (to
# even on a tie, and a carry into one digit more), zero and negative zero.
scripted seq_format_flags seq 'for f in %+e %-8.3e "% g" %05.1f %#.0f %#.0e %G %F %-+12.4E %012e; do $t -f "$f|" -3 4 12345; done'
scripted seq_format_round seq 'for f in %.0e %.1e %.2g %.1g %.3g %#.3g %#.2g %.0g %#.0g %.g; do $t -f "$f|" 25 50 1175; done'
scripted seq_format_huge seq 'for f in %g %.16e %.17e %.30g %#.30g %.20e %f %.5g; do $t -f "$f|" 999999999999999999 999999999999999999; $t -f "$f|" 123456789012345678 123456789012345678; done'
scripted seq_format_zero seq 'for f in %e %#g %.0g %#.3g %.0e %#.0e %g %+g "% g" %a %#a %.3a %f; do $t -f "$f|" 0 0; $t -f "$f|" -0 -0; done'
scripted seq_format_wide seq 'for f in %.30f %-+40.20e %50g %-50g %.30e; do $t -f "$f|" -123 -123; done'
scripted seq_format_hex seq 'for f in %.0a %.1a %.2a %#a %#.0a %A %+.3a %010a %-12a %.15a %.16a %La; do $t -f "$f|" 1 6 31; $t -f "$f|" 511 512 1023; $t -f "$f|" 65535 65535; done'
scripted seq_format_hex_big seq 'for f in %a %A %.2a %.0a %-30a; do $t -f "$f|" 999999999999999999 999999999999999999; $t -f "$f|" -1000000 -1000000; done'
run seq_format_long_opt $none seq --format=%g --separator=: 1 3
run seq_format_none $none seq -f abc 1 2
run seq_format_empty $none seq --format= 1 3
run seq_format_unknown $none seq -f %d 1 2
run seq_format_quoted $none seq -f $'it\'s\n%s' 1 2
run seq_format_ends $none seq -f %5 1 2
run seq_format_ends_dash $none seq -f '%%%-' 1 2
run seq_format_two  $none seq -f %g%g 1 2
run seq_format_percent_end $none seq -f '%g%%%' 1 2
run seq_format_only_percent $none seq -f %% 1 2
run seq_format_length $none seq -f %lf 1 2
run seq_format_star $none seq -f '%*g' 1 2
run seq_format_point $none seq -f '%5.2.3g' 1 2
run seq_format_width $none seq -f %g -w 1 2
run seq_format_missing $none seq -f
run seq_format_long_missing $none seq --format
run seq_format_bad_operand $none seq -f a 1 x
run seq_format_write_error $none seq -f '%2147483648g' 1 1
run seq_dashdash    $none seq -- -1 2
run seq_dashdash_options $none seq -w -- -2 1
run seq_option_after $none seq 1 -w 3
run seq_option_last $none seq 1 3 -w
run seq_letters     $none seq -ws: 1 3
run seq_letter_digit $none seq -w1 3
run seq_number_letter $none seq -1w 3
run seq_dash        $none seq - 1
run seq_bad_option  $none seq -x 1
run seq_bad_long    $none seq --bogus 1
run seq_zero_step_first $none seq 1 0 x
run seq_bad_first   $none seq x 0 1
run seq_quoted      $none seq "it's"
run seq_extra_dashes $none seq 1 2 3 --
run seq_format_dash_value $none seq -f -%g 3
run seq_extremes    $none seq -999999999999999999 999999999999999999 999999999999999999
run seq_width_extremes $none seq -w -999999999999999999 -999999999999999998

scripted tee_files   tee 'printf "a
b
" | $t x.txt y.txt; echo "status $?"; cat x.txt y.txt'
scripted tee_append  tee 'printf "old
" > x.txt; printf "new
" | $t -a x.txt; cat x.txt'
scripted tee_empties tee 'printf "old line
" > x.txt; printf "new
" | $t x.txt; cat x.txt'
scripted tee_twice   tee 'printf "a
" | $t -a x.txt x.txt; cat x.txt'
scripted tee_option_after tee 'printf "1
" > x.txt; printf "2
" | $t x.txt --append; cat x.txt'
scripted tee_dash    tee 'printf "a
" | $t -; cat ./-'
scripted tee_dashdash tee 'printf "a
" | $t -- -a; cat ./-a'
scripted tee_big     tee '$t x.txt < ../big.txt | cmp - ../big.txt; cmp x.txt ../big.txt; echo "status $?"'
run tee_none        a.txt tee
run tee_missing     a.txt tee missing/x.txt
run tee_folder      a.txt tee folder
run tee_full        a.txt tee /dev/full
run tee_bad_option  a.txt tee -x
run tee_bad_long    a.txt tee --bogus
scripted tee_prefix  tee 'printf "1
" > x.txt; printf "2
" | $t --app x.txt; cat x.txt'
scripted tee_cluster tee 'printf "1
" > x.txt; printf "2
" | $t -aa x.txt; cat x.txt'
run tee_append_value a.txt tee --append=x

run pwd             $none pwd
run pwd_physical    $none pwd -P
run pwd_logical     $none pwd -L
run pwd_operands    $none pwd a b
run pwd_dashdash    $none pwd -- a
run pwd_bad_option  $none pwd -x
run pwd_cluster     $none pwd -LP
run pwd_long_prefix $none pwd --logi
run pwd_last_wins   $none pwd --logical --physical
run pwd_bad_letter  $none pwd -LQ
run pwd_bad_long    $none pwd --bogus

# tr
run tr_upper        big.txt tr a-z A-Z
run tr_shorter      a.txt tr 'a-z' 'A-C'
run tr_truncate     a.txt tr -t 'a-z' 'A-C'
run tr_escapes      spaces.txt tr '\t\v\f\r\n\\' 'TVFRN/'
run tr_octal        a.txt tr '\157\40' '0_'
run tr_ambiguous    a.txt tr '\400' x
run tr_backslash    a.txt tr 'e' '\'
run tr_bytes        bytes.bin tr '\0-\377' '[x*128]-'
run tr_delete       a.txt tr -d 'o\n'
run tr_squeeze      spaces.txt tr -s ' \n'
run tr_squeeze_map  a.txt tr -s 'a-z' 'x'
run tr_delete_squeeze a.txt tr -ds 'e' 'o'
run tr_complement   a.txt tr -c 'a-z' '_'
run tr_words        spaces.txt tr -cs '[:alnum:]' '\n'
run tr_delete_not   bytes.bin tr -Cd '[:print:]'
run tr_classes      spaces.txt tr '[:lower:][:space:]' '[:upper:][-*]'
run tr_class_list   bytes.bin tr -d '[:cntrl:][:punct:][:xdigit:]'
run tr_equivalence  a.txt tr -d '[=o=]'
run tr_repeat       a.txt tr 'a-z' '[x*3][y*]z'
run tr_dash_ends    a.txt tr 'e-' '-x'
run tr_option_set   a.txt tr o -d
run tr_dashdash     a.txt tr -- -o xy
run tr_missing      a.txt tr
run tr_missing_set2 a.txt tr abc
run tr_missing_ds   a.txt tr -ds a
run tr_extra        a.txt tr a b c
run tr_extra_d      a.txt tr -d a b
run tr_reversed     a.txt tr 'z-a' x
run tr_bad_class    a.txt tr '[:nope:]' x
run tr_bad_repeat   a.txt tr a '[x*09]'
run tr_repeat_set1  a.txt tr '[x*]' a
run tr_misaligned   a.txt tr 'a-z' '[:upper:]'
run tr_set2_class   a.txt tr a '[:digit:]'
run tr_empty_set2   a.txt tr a ''
run tr_bad_option   a.txt tr -x a b
run tr_bad_long     a.txt tr --nope a b
limit tr_long_set   'longer than 65536' a.txt tr a '[b*70000]'

# uniq
printf 'a\na\nb\nc\nc\nc\nd' > dups.txt
printf 'x\nx\n\n\ny\nx\nx' > dups2.txt
awk 'BEGIN { for (i = 0; i < 50000; i++) print int(i / 7) }' > runs.txt
run uniq_stdin      dups.txt uniq
run uniq_file       $none uniq dups.txt
run uniq_count      $none uniq -c dups.txt
run uniq_repeated   $none uniq -d dups.txt
run uniq_unique     $none uniq -u dups.txt
run uniq_cd         $none uniq -cd dups2.txt
run uniq_du         $none uniq -d -u dups.txt
run uniq_long_opts  $none uniq --count --unique dups2.txt
run uniq_option_after $none uniq dups.txt -c
run uniq_dash       dups2.txt uniq -c -
run uniq_runs       $none uniq -c runs.txt
run uniq_big        $none uniq big.txt
run uniq_bytes      $none uniq -c bytes.bin
run uniq_empty      $none uniq empty.txt
scripted uniq_output uniq '$t -c ../dups.txt out.txt; echo "status $?"; cat out.txt; $t ../missing.txt out2.txt; echo "status $?"; ls'
run uniq_output_dash $none uniq dups.txt -
run uniq_missing    $none uniq missing.txt
run uniq_folder     $none uniq folder
run uniq_no_folder  $none uniq dups.txt missing/out.txt
run uniq_full       $none uniq dups.txt /dev/full
run uniq_extra      $none uniq a b c
run uniq_bad_option $none uniq -x
run uniq_bad_long   $none uniq --bogus
run uniq_long_prefix $none uniq --cou --rep dups2.txt
run uniq_ambiguous  $none uniq --c dups.txt
run uniq_long_value $none uniq --count=x dups.txt
limit uniq_long_line "longer than 65536 bytes" long_line.txt uniq

# cut
run cut_bytes       $none cut -b 1,3-4 a.txt twelve.txt
run cut_bytes_to    $none cut -b -2 a.txt bytes.bin
run cut_bytes_from  $none cut -c 3- a.txt partial.txt
run cut_bytes_merge $none cut -b 1-3,2-5,8 a.txt
run cut_bytes_blank $none cut -b '1 3' a.txt
run cut_bytes_out   $none cut -b 1-2,4-5,6 --output-delimiter=XY a.txt
run cut_complement  $none cut -b 2-3 --complement a.txt
run cut_fields      $none cut -d ' ' -f 2 a.txt
run cut_fields_tab  $none cut -f 2 spaces.txt
run cut_fields_only $none cut -d ' ' -f 2 -s a.txt
run cut_fields_many $none cut -d: -f1,3- --output-delimiter=++ /etc/passwd
run cut_fields_long $none cut --fields=1 --delim=' ' a.txt
run cut_stdin       a.txt cut -b 2
run cut_dash        bytes.bin cut -b 1-3 a.txt - a.txt
run cut_big         $none cut -b 5-9 big.txt
run cut_big_fields  $none cut -d ' ' -f 2,4 big.txt
scripted cut_field_cases cut 'printf "a:b:c\nno delim\n1:2\n:\n::x\nlast:" | $t -d: -f2; printf "a:b" | $t -d: -f1; printf "x" | $t -d: -f2 -s; printf "a:b:c\n" | $t -d: -f2 --complement'
scripted cut_zero    cut 'printf "a:b\0c:d\0" | $t -z -d: -f2 | od -c'
scripted cut_nul_delim cut 'printf "a\0b\n" | $t -d "" -f2'
run cut_missing     $none cut -b 1 missing.txt a.txt
run cut_folder      $none cut -f 1 folder a.txt
run cut_no_list     $none cut a.txt
run cut_two_lists   $none cut -b 1 -f 2 a.txt
run cut_from_zero   $none cut -f 0 a.txt
run cut_zero_range  $none cut -b 0-2 a.txt
run cut_decreasing  $none cut -b 3-1 a.txt
run cut_bad_range   $none cut -f 1-2-3 a.txt
run cut_no_endpoint $none cut -b - a.txt
run cut_bad_list    $none cut -f 1x,2 a.txt
run cut_too_large   $none cut -b 99999999999999999999 a.txt
run cut_trailing    $none cut -b 1, a.txt
run cut_delimiter   $none cut -f 1 -d ab a.txt
run cut_delim_bytes $none cut -b 1 -d : a.txt
run cut_only_bytes  $none cut -b 1 -s a.txt
run cut_bad_option  $none cut -x a.txt
run cut_no_value    $none cut -b
run cut_ambiguous   $none cut --c 1 a.txt
run cut_long_value  $none cut --complement=x -b 1 a.txt
run cut_long_needs  $none cut --output-delimiter
run cut_option_after $none cut a.txt -b 1 -- twelve.txt
limit cut_hold      'static memory limit' long_line.txt cut -f 2

# nl
printf 'a\n\n\nb\n  \nc' > blanks.txt
printf 'a\n\\:\\:\\:\nh\n\n\\:\\:\nb\n\n\\:\nf\n\\:\\:x\n\\:\\:\nb2\n\\:' > sections.txt
run nl_default      $none nl blanks.txt
run nl_stdin        blanks.txt nl
run nl_all          $none nl -b a blanks.txt
run nl_none         $none nl -bn blanks.txt
run nl_width_sep    $none nl -w 3 -s '|' blanks.txt
run nl_empty_sep    $none nl -s '' blanks.txt
run nl_long_sep     $none nl -s ' :: ' blanks.txt
run nl_left         $none nl -n ln blanks.txt
run nl_zeros        $none nl -nrz -v -3 blanks.txt
run nl_start_step   $none nl -v 5 -i 10 big.txt
run nl_sections     $none nl sections.txt
run nl_section_styles $none nl -h a -f t sections.txt
run nl_no_restart   $none nl -p -ha -fa sections.txt
run nl_files        partial.txt nl blanks.txt - a.txt
run nl_bytes        $none nl bytes.bin
run nl_long_line    $none nl long_line.txt
run nl_missing      $none nl missing.txt a.txt
run nl_folder       $none nl folder a.txt
run nl_bad_style    $none nl -b x a.txt
run nl_bad_format   $none nl -n zz a.txt
run nl_bad_width    $none nl -w abc a.txt
run nl_zero_width   $none nl -w 0 a.txt
run nl_bad_start    $none nl -v x a.txt
run nl_no_argument  $none nl a.txt -b
run nl_bad_option   $none nl -x a.txt

# fold
printf 'abc\tdefgh ijk\bl\rmnopqrstu vwxyz abc def\n\b\b\bx\tab\t\tc  d\n\nshort\nno newline at the end, with words' > columns.txt
run fold_default    $none fold big.txt
run fold_stdin      columns.txt fold -w 5
run fold_width      $none fold -w 5 columns.txt
run fold_joined     $none fold -w7 columns.txt
run fold_old        $none fold -3 columns.txt
run fold_spaces     $none fold -s -w 5 columns.txt
run fold_spaces_wide $none fold -s12 columns.txt
run fold_bytes      $none fold -b -w 5 columns.txt
run fold_all        $none fold -sb3 columns.txt
run fold_long_opts  $none fold --spaces --bytes -w 4 columns.txt
run fold_option_after $none fold columns.txt -w 6
run fold_binary     $none fold -w 2 bytes.bin
run fold_long_line  $none fold -s -w 1000 long_line.txt big.txt
run fold_files      a.txt fold -w 3 a.txt - partial.txt
run fold_missing    $none fold missing.txt a.txt
run fold_folder     $none fold folder a.txt
run fold_zero       $none fold -w 0 a.txt
run fold_bad_width  $none fold -w x a.txt
run fold_bad_digits $none fold -3x a.txt
run fold_no_width   $none fold a.txt -w
run fold_bad_option $none fold -x a.txt
limit fold_held     "longer than 65536 bytes" long_line.txt fold -w 100000

# tail
run tail_default    $none tail twelve.txt
run tail_n          $none tail -n 3 twelve.txt
run tail_n_joined   $none tail -n3 twelve.txt
run tail_n_minus    $none tail -n -2 twelve.txt
run tail_lines      $none tail --lines=2 twelve.txt
run tail_short_long $none tail --li 1 twelve.txt
run tail_old        $none tail -2 twelve.txt
run tail_old_plus   $none tail +11 twelve.txt
run tail_old_bytes  $none tail -3c partial.txt
run tail_old_two    $none tail -3 twelve.txt a.txt
run tail_plus       $none tail -n +3 a.txt twelve.txt
run tail_plus_zero  $none tail -n +0 partial.txt
run tail_zero       $none tail -n 0 twelve.txt folder missing.txt
run tail_partial    $none tail -n 1 partial.txt
run tail_bytes      $none tail -c 5 bytes.bin
run tail_bytes_plus $none tail -c +4 bytes.bin
run tail_files      $none tail -n 2 a.txt twelve.txt partial.txt
run tail_quiet      $none tail -q -n 1 a.txt twelve.txt
run tail_verbose    $none tail -v -n 1 a.txt
run tail_stdin      twelve.txt tail -n 4
run tail_no_arguments twelve.txt tail
run tail_dash       twelve.txt tail -n 1 a.txt - a.txt
run tail_big        $none tail -n 25000 big.txt
run tail_big_stdin  big.txt tail -n 20000
run tail_big_plus   $none tail -n +29990 big.txt
run tail_long_line  $none tail -n 1 long_line.txt
run tail_empty      $none tail empty.txt
run tail_missing    $none tail -n 1 missing.txt a.txt
run tail_folder     $none tail -n 1 folder a.txt
run tail_bad_number $none tail -n abc a.txt
run tail_too_large  $none tail -n 99999999999999999999 a.txt
run tail_largest    $none tail -n 18446744073709551615 a.txt
run tail_no_number  $none tail a.txt -n
run tail_context    $none tail -3 a.txt -v
run tail_bad_option $none tail -x a.txt
run tail_bad_long   $none tail --bogus a.txt
run tail_ambiguous  $none tail --s a.txt
run tail_long_value $none tail --verbose=1 a.txt
run tail_dashdash   $none tail -n 1 -- a.txt
limit tail_ring     'static memory limit' /dev/zero tail -n 1
limit tail_ring_c   'static memory limit' /dev/zero tail -c 2000000

# paste
run paste_two       $none paste a.txt twelve.txt
run paste_ragged    $none paste twelve.txt partial.txt empty.txt a.txt
run paste_stdin     a.txt paste
run paste_dashes    twelve.txt paste - a.txt -
run paste_d         $none paste -d ',:' twelve.txt a.txt twelve.txt
run paste_d_escapes $none paste -d '\t\\\0n\q' a.txt twelve.txt a.txt twelve.txt a.txt
run paste_d_empty   $none paste -d '' a.txt twelve.txt
run paste_d_long    $none paste a.txt --delimiters=+ twelve.txt
run paste_serial    $none paste -s twelve.txt partial.txt empty.txt a.txt
run paste_serial_d  $none paste -sd ', ' twelve.txt a.txt
run paste_big       $none paste big.txt long_line.txt bytes.bin
run paste_missing   $none paste a.txt missing.txt
run paste_serial_missing $none paste -s missing.txt a.txt
run paste_folder    $none paste a.txt folder twelve.txt
run paste_serial_folder $none paste --serial folder a.txt
run paste_bad_option $none paste -x a.txt
run paste_no_list   $none paste a.txt -d
run paste_backslash $none paste -d 'a\' a.txt
limit paste_too_many 'the limit is 32' $none paste $(for i in $(seq 33); do printf 'a.txt '; done)

# sum, cksum
run sum_file        $none sum a.txt
run sum_files       $none sum a.txt bytes.bin empty.txt big.txt
run sum_stdin       big.txt sum
run sum_sysv        $none sum -s a.txt bytes.bin big.txt
run sum_sysv_long   $none sum --sysv empty.txt
run sum_sysv_stdin  bytes.bin sum -s
run sum_last_wins   $none sum -sr a.txt
run sum_dash        a.txt sum - partial.txt
run sum_missing     $none sum missing.txt a.txt
run sum_folder      $none sum folder
run sum_locked      $none sum locked.txt
run sum_bad_option  $none sum -x a.txt
run sum_bad_long    $none sum --bogus
run sum_long_prefix $none sum --sy a.txt
run sum_dashdash    $none sum -- -s
run cksum_file      $none cksum a.txt
run cksum_files     $none cksum a.txt bytes.bin empty.txt big.txt long_line.txt
run cksum_stdin     big.txt cksum
run cksum_empty     $none cksum
run cksum_dash      bytes.bin cksum a.txt -
run cksum_dashdash  $none cksum -- a.txt
run cksum_missing   $none cksum missing.txt a.txt
run cksum_folder    $none cksum folder
run cksum_bad_option $none cksum -x
run cksum_bad_long  $none cksum --bogus a.txt

# tac, comm, join
printf 'abXYcdXYe' > separated.txt
printf 'xaaaayaaaz' > overlaps.txt
run tac_file        $none tac twelve.txt
run tac_partial     $none tac partial.txt a.txt
run tac_stdin       twelve.txt tac
run tac_dash        a.txt tac twelve.txt - partial.txt
run tac_empty       $none tac empty.txt
run tac_blanks      $none tac blanks.txt
run tac_bytes       $none tac bytes.bin
run tac_big         $none tac big.txt long_line.txt
run tac_before      $none tac -b blanks.txt
run tac_separator   $none tac -s XY separated.txt
run tac_sep_joined  $none tac -sXY -b separated.txt
run tac_sep_long    $none tac --separator=XY --before separated.txt
run tac_sep_next    $none tac --sep XY separated.txt
run tac_overlaps    $none tac -s aa overlaps.txt
run tac_overlaps_b  $none tac -b -s aa overlaps.txt
run tac_sep_empty   $none tac -s '' twelve.txt
run tac_sep_last    $none tac -s X -s Y separated.txt
run tac_option_after $none tac separated.txt -s XY
run tac_dashdash    $none tac -- -b
run tac_missing     $none tac a.txt missing.txt partial.txt
run tac_folder      $none tac folder a.txt
run tac_locked      $none tac locked.txt
run tac_bad_option  $none tac -x a.txt
run tac_bad_long    $none tac --bogus a.txt
run tac_no_sep      $none tac a.txt -s
run tac_no_sep_long $none tac a.txt --separator
run tac_long_value  $none tac --before=1 a.txt
run tac_cluster     $none tac -bsXY separated.txt
run tac_long_prefix $none tac --bef --sep XY separated.txt
limit tac_long_separator 'longer than 4096 bytes' $none tac -s "$(head -c 5000 /dev/zero | tr '\0' a)" a.txt
limit tac_held      'static memory limit' /dev/zero tac

printf 'a\nb\nd\ne' > sorted1.txt
printf 'b\nc\ne\nf\n' > sorted2.txt
printf 'a\nc\nb\n' > unsorted1.txt
printf 'b\na\nc\n' > unsorted2.txt
printf 'b\n' > only_b.txt
printf 'a\0b\na\nab\n\200\n' > bytes_sorted.txt
awk 'BEGIN { for (i = 0; i < 30000; i += 3) printf "%06d\n", i }' > thirds.txt
awk 'BEGIN { for (i = 0; i < 30000; i += 2) printf "%06d\n", i }' > halves.txt
run comm_default    $none comm sorted1.txt sorted2.txt
run comm_1          $none comm -1 sorted1.txt sorted2.txt
run comm_2          $none comm -2 sorted1.txt sorted2.txt
run comm_3          $none comm -3 sorted1.txt sorted2.txt
run comm_12         $none comm -12 sorted1.txt sorted2.txt
run comm_1_3        $none comm -1 -3 sorted1.txt sorted2.txt
run comm_123        $none comm -123 sorted1.txt sorted2.txt
run comm_same       $none comm a.txt a.txt
run comm_empty      $none comm empty.txt sorted2.txt
run comm_empty2     $none comm sorted1.txt empty.txt
run comm_stdin      sorted2.txt comm sorted1.txt -
run comm_stdin1     sorted1.txt comm -3 - sorted2.txt
run comm_bytes      $none comm bytes_sorted.txt bytes_sorted.txt
run comm_big        $none comm thirds.txt halves.txt
run comm_big_12     $none comm -12 halves.txt thirds.txt
run comm_delimiter  $none comm --output-delimiter=:: sorted1.txt sorted2.txt
run comm_delim_2    $none comm -1 --output-delimiter : sorted1.txt sorted2.txt
run comm_delim_empty $none comm --output-delimiter= sorted1.txt sorted2.txt
run comm_delim_same $none comm --output-delimiter=x --output-delimiter=x sorted1.txt sorted2.txt
run comm_delim_twice $none comm --output-delimiter=x --output-delimiter=y sorted1.txt sorted2.txt
run comm_total      $none comm --total sorted1.txt sorted2.txt
run comm_total_12   $none comm -12 --total --output-delimiter=, sorted1.txt sorted2.txt
run comm_unsorted   $none comm unsorted1.txt only_b.txt
run comm_unsorted2  $none comm only_b.txt unsorted1.txt
run comm_unseen     $none comm unsorted2.txt sorted2.txt
run comm_check      $none comm --check-order unsorted2.txt sorted2.txt
run comm_check_ok   $none comm --check-order sorted1.txt sorted2.txt
run comm_nocheck    $none comm --nocheck-order unsorted1.txt only_b.txt
run comm_total_unsorted $none comm --total unsorted1.txt only_b.txt
run comm_short_long $none comm --c unsorted2.txt sorted2.txt
run comm_option_after $none comm sorted1.txt sorted2.txt -3
run comm_dashdash   $none comm -- sorted1.txt sorted2.txt
run comm_none       $none comm
run comm_one        $none comm sorted1.txt
run comm_one_after  $none comm sorted1.txt -1
run comm_extra      $none comm a.txt b.txt c.txt
run comm_missing    $none comm missing.txt a.txt
run comm_missing2   $none comm a.txt missing.txt
run comm_folder     $none comm folder a.txt
run comm_folder2    $none comm a.txt folder
run comm_bad_option $none comm -x a.txt a.txt
run comm_bad_long   $none comm --bogus a.txt a.txt
run comm_no_delim   $none comm a.txt a.txt --output-delimiter
run comm_long_value $none comm --total=1 a.txt a.txt
limit comm_held     'static memory limit' $none comm long_line.txt a.txt

printf '1 a\n2 b\n2 bb\n3 c\n5 e' > join1.txt
printf '1 x y\n2 p\n2 q\n4 z\n5 w\n' > join2.txt
printf '  1   a  b \n2\tq\n\n   \n3\n' > join_blanks.txt
printf '1 z\n2 r\n3 s\n' > join_keys.txt
printf 'a:1:x\nb:2:y\nc::z\n' > join_colon1.txt
printf '1:A\n2:B\n:C\n' > join_colon2.txt
printf 'a:\n:b\n' > join_empty1.txt
printf 'a:x\n' > join_empty2.txt
printf '1 a\n3 c\n2 b\n4 d\n' > join_unsorted.txt
printf '1 a\n1 b\n1 c\n' > join_dups.txt
printf 'k a\0b\nk\n' > join_bytes.txt
awk 'BEGIN { for (i = 0; i < 30000; i += 3) printf "%06d three %d\n", i, i }' > join_thirds.txt
awk 'BEGIN { for (i = 0; i < 30000; i += 2) printf "%06d two\n", i }' > join_halves.txt
awk 'BEGIN { for (i = 0; i < 40000; i++) printf "same line %d with some words\n", i }' > join_same_key.txt
run join_default    $none join join1.txt join2.txt
run join_reversed   $none join join2.txt join1.txt
run join_blanks     $none join join_blanks.txt join_keys.txt
run join_fields     $none join -1 2 -2 1 join1.txt join2.txt
run join_j          $none join -j 1 join2.txt join2.txt
run join_j2         $none join -j1 join1.txt join2.txt
run join_plus       $none join -1 +1 join1.txt join2.txt
run join_huge_field $none join -1 99999999999999999999 join1.txt join2.txt
run join_tab        $none join -t: -1 2 join_colon1.txt join_colon2.txt
run join_tab_joined $none join -t : -j 1 join_colon2.txt join_colon2.txt
run join_tab_whole  $none join -t '' join2.txt join2.txt
run join_tab_zero   $none join -t '\0' join1.txt join2.txt
run join_tab_same   $none join -t: -t: join_colon2.txt join_colon2.txt
run join_empty_fill $none join -t: -e X join_empty1.txt join_empty2.txt
run join_a1         $none join -a1 join1.txt join2.txt
run join_a12        $none join -a 2 -a 1 join1.txt join2.txt
run join_a2_fill    $none join -t: -a 1 -e X join_empty1.txt join_empty2.txt
run join_v1         $none join -v1 join1.txt join2.txt
run join_v2_a1      $none join -v 2 -a 1 join1.txt join2.txt
run join_dups       $none join join_dups.txt join_dups.txt
run join_bytes      $none join join_bytes.txt join_bytes.txt
run join_empty      $none join empty.txt join2.txt
run join_empty2     $none join -a1 join1.txt empty.txt
run join_stdin      join2.txt join join1.txt -
run join_stdin1     join1.txt join -a2 - join2.txt
run join_big        $none join join_thirds.txt join_halves.txt
run join_big_v      $none join -v 2 join_thirds.txt join_halves.txt
run join_same_key   $none join -1 2 -2 2 -v 1 join1.txt join_same_key.txt
run join_unsorted   $none join join_unsorted.txt join2.txt
run join_unsorted2  $none join join2.txt join_unsorted.txt
run join_unsorted_a $none join -a1 join_unsorted.txt join2.txt
run join_check      $none join --check-order join_unsorted.txt join2.txt
run join_nocheck    $none join --nocheck-order join_unsorted.txt join2.txt
run join_unseen     $none join join_unsorted.txt join_unsorted.txt
run join_option_after $none join join1.txt join2.txt -a1
run join_dashdash   $none join -- join1.txt join2.txt
run join_none       $none join
run join_one        $none join join1.txt
run join_one_after  $none join join1.txt -t:
run join_extra      $none join join1.txt join2.txt join3.txt
run join_missing    $none join missing.txt join1.txt
run join_missing2   $none join join1.txt missing.txt
run join_folder     $none join folder join1.txt
run join_folder2    $none join join1.txt folder
run join_multi_tab  $none join -t ab join1.txt join2.txt
run join_tabs       $none join -t: -t, join1.txt join2.txt
run join_zero_field $none join -1 0 join1.txt join2.txt
run join_bad_field  $none join -2 x join1.txt join2.txt
run join_bad_a      $none join -a 3 join1.txt join2.txt
run join_bad_v      $none join -v x join1.txt join2.txt
run join_fields_twice $none join -1 2 -1 3 join1.txt join2.txt
run join_j_conflict $none join -j 1 -2 2 join1.txt join2.txt
run join_fillers    $none join -e a -e b join1.txt join2.txt
run join_bad_option $none join -x join1.txt join2.txt
run join_bad_long   $none join --bogus join1.txt join2.txt
run join_no_value   $none join join1.txt join2.txt -t
run join_long_value $none join --check-order=1 join1.txt join2.txt
limit join_held     'static memory limit' $none join long_line.txt join1.txt
limit join_group    'static memory limit' $none join join_same_key.txt join_same_key.txt
# (end of tac, comm, join)

# expand, unexpand, od
printf 'a\tb\tc\n\tlead\n12345678\tx\n1234567\ty\nab\bc\td\n\b\b\tz\n  \t  mixed \t end\t\nno newline\tat end' > tabs.txt
printf 'one\t' > tab_end.txt
printf 'two\tthree\n' > tab_start.txt
run expand_default  $none expand tabs.txt
run expand_stdin    tabs.txt expand
run expand_t        $none expand -t 4 tabs.txt
run expand_t_joined $none expand -t3 tabs.txt
run expand_old      $none expand -2 tabs.txt
run expand_old_list $none expand -2,5,9 tabs.txt
run expand_long     $none expand --tabs=5 tabs.txt
run expand_long_next $none expand --tabs 6 tabs.txt
run expand_list     $none expand -t 2,5,11 tabs.txt
run expand_list_blanks $none expand -t '3 7' -t 9 tabs.txt
run expand_extend   $none expand -t 2,5,/4 tabs.txt
run expand_increment $none expand -t 2,5,+4 tabs.txt
run expand_only_extend $none expand -t /3 tabs.txt
run expand_initial  $none expand -i tabs.txt
run expand_initial_long $none expand --initial -t 3 tabs.txt
run expand_files    tab_start.txt expand tab_end.txt - tabs.txt
run expand_bytes    $none expand bytes.bin
run expand_big      $none expand -t 7 big.txt spaces.txt
run expand_long_line $none expand long_line.txt
run expand_empty    $none expand empty.txt
run expand_option_after $none expand tabs.txt -t 3
run expand_dashdash $none expand -t 3 -- tabs.txt
run expand_missing  $none expand missing.txt tabs.txt
run expand_folder   $none expand folder tabs.txt
run expand_zero     $none expand -t 0 tabs.txt
run expand_zero_list $none expand -t 3,0 tabs.txt
run expand_descending $none expand -t 5,3 tabs.txt
run expand_same     $none expand -t 4,4 tabs.txt
run expand_bad_char $none expand -t 4x tabs.txt
run expand_bad_list $none expand -t 2,a,4 tabs.txt
run expand_late_slash $none expand -t 2,5/3 tabs.txt
run expand_two_slashes $none expand -t /2,/3 tabs.txt
run expand_slash_plus $none expand -t 2,/3 -t +4 tabs.txt
run expand_too_large $none expand -t 99999999999999999999 tabs.txt
run expand_empty_list $none expand -t '' tabs.txt
run expand_no_list  $none expand tabs.txt -t
run expand_bad_option $none expand -x tabs.txt
run expand_bad_long $none expand --bogus tabs.txt
run expand_long_needs $none expand --tabs
run expand_long_value $none expand --initial=1 tabs.txt
printf '        eight\n    four  two\n         nine\n\t  tab then spaces\n  \t two then tab\na       b        c\nx y  z   w    v\n       \t seven tab\nab\b      bs\n    \n               \nend  no newline   ' > runs_of_blanks.txt
expand big.txt > big_spaces.txt
run unexpand_default $none unexpand runs_of_blanks.txt
run unexpand_stdin  runs_of_blanks.txt unexpand
run unexpand_all    $none unexpand -a runs_of_blanks.txt
run unexpand_all_long $none unexpand --all runs_of_blanks.txt
run unexpand_t      $none unexpand -t 4 runs_of_blanks.txt
run unexpand_t_joined $none unexpand -t2 runs_of_blanks.txt
run unexpand_list   $none unexpand -t 2,6,9 runs_of_blanks.txt
run unexpand_extend $none unexpand -t 3,/5 runs_of_blanks.txt
run unexpand_increment $none unexpand --tabs=3,+2 runs_of_blanks.txt
run unexpand_first_only $none unexpand -t 4 --first-only runs_of_blanks.txt
run unexpand_old    $none unexpand -3 runs_of_blanks.txt
run unexpand_old_list $none unexpand -2,5 -a runs_of_blanks.txt
run unexpand_old_digits $none unexpand -1 -2 runs_of_blanks.txt
run unexpand_files  tab_start.txt unexpand -a runs_of_blanks.txt - tabs.txt
run unexpand_tabs   $none unexpand -a tabs.txt
run unexpand_bytes  $none unexpand -a bytes.bin
run unexpand_big    $none unexpand -a big_spaces.txt spaces.txt
run unexpand_long_line $none unexpand long_line.txt
run unexpand_empty  $none unexpand empty.txt
run unexpand_dashdash $none unexpand -a -- runs_of_blanks.txt
run unexpand_option_after $none unexpand runs_of_blanks.txt -a
run unexpand_missing $none unexpand missing.txt runs_of_blanks.txt
run unexpand_folder $none unexpand folder runs_of_blanks.txt
run unexpand_zero   $none unexpand -t 0 runs_of_blanks.txt
run unexpand_descending $none unexpand -t 6,2 runs_of_blanks.txt
run unexpand_bad_char $none unexpand -t 3y runs_of_blanks.txt
run unexpand_digits_then_t $none unexpand -4 -t 2 runs_of_blanks.txt
run unexpand_no_list $none unexpand -t
run unexpand_bad_option $none unexpand -x runs_of_blanks.txt
run unexpand_bad_long $none unexpand --bogus runs_of_blanks.txt
run unexpand_long_value $none unexpand --all=yes runs_of_blanks.txt
run unexpand_shortened $none unexpand --f runs_of_blanks.txt
head -c 100 /dev/zero > zeros.bin
awk 'BEGIN { for (i = 0; i < 256; i++) printf "%c", i }' > all_bytes.bin
printf 'abcdefghijklmnopabcdefghijklmnopabcdefghijklmnopXabcdefghijklmnop' > repeats.txt
run od_default      $none od a.txt
run od_stdin        a.txt od
run od_empty        $none od empty.txt
run od_odd          $none od partial.txt
run od_c            $none od -c bytes.bin
run od_c_all        $none od -c all_bytes.bin
run od_x            $none od -x a.txt
run od_cx           $none od -c -x a.txt
run od_named        $none od -a all_bytes.bin
run od_old_letters  $none od -bdios partial.txt
run od_undocumented $none od -B -D -h -H -I -L -O -X all_bytes.bin
run od_t_sizes      $none od -t o1 -t o2 -t o4 -t o8 all_bytes.bin
run od_t_signed     $none od -t d1 -t d2 -t d4 -t d8 all_bytes.bin
run od_t_unsigned   $none od -t u1 -t uS -t uI -t uL all_bytes.bin
run od_t_hex        $none od -t x1xCxSxI -t xL all_bytes.bin
run od_t_int        $none od -t d -t x -t o bytes.bin
run od_t_trailer    $none od -t x1z -t cz bytes.bin
run od_t_long       $none od --format=d2 --format c a.txt
run od_odd_formats  $none od -t x8 -c partial.txt
run od_address_d    $none od -A d big.txt
run od_address_x    $none od -Ax -c big.txt
run od_address_n    $none od -A n -t x1 a.txt
run od_address_long $none od --address-radix=x a.txt
run od_address_first $none od -A dx a.txt
run od_repeats      $none od -c repeats.txt
run od_zeros        $none od zeros.bin
run od_zeros_v      $none od -v zeros.bin
run od_zeros_long_v $none od --output-duplicates -t x1 zeros.bin
run od_width        $none od -w4 -c a.txt
run od_width_bare   $none od -w -t x1 big.txt
run od_width_long   $none od --width=8 -x a.txt
run od_width_odd    $none od -w3 a.txt
run od_width_odd_missing $none od -w3 missing.txt a.txt
run od_files        a.txt od partial.txt - bytes.bin
run od_big          $none od -t x4 big.txt
run od_big_stdin    big.txt od -c
run od_long_line    $none od long_line.txt
run od_missing      $none od missing.txt a.txt
run od_only_missing $none od missing.txt
run od_missing_later $none od a.txt missing.txt a.txt
run od_missing_last $none od a.txt missing.txt
run od_folder       $none od folder a.txt
run od_folder_later $none od twelve.txt folder a.txt big.txt
run od_dashdash     $none od -c -- a.txt
run od_option_after $none od a.txt -c
run od_bad_radix    $none od -A q a.txt
run od_bad_type     $none od -t q a.txt
run od_bad_type_rest $none od -t x2y a.txt
run od_bad_size     $none od -t x3 a.txt
run od_bad_sizes    $none od -t o9 -t u0 a.txt
run od_huge_size    $none od -t x99999999999 a.txt
run od_bad_width    $none od -wx a.txt
run od_bad_suffix   $none od -w12x a.txt
run od_bad_long_width $none od --width= a.txt
run od_no_format    $none od -t
run od_no_radix     $none od a.txt -A
run od_bad_option   $none od -q a.txt
run od_bad_long     $none od --bogus a.txt
run od_ambiguous    $none od --s a.txt
run od_long_value   $none od --output-duplicates=1 a.txt
limit od_wide       'static memory limit' a.txt od -w100000
# (end of expand, unexpand, od)

# base64, base32, md5sum, sha1sum, sha256sum
printf 'aGVsbG8gd29y\nbGQ=\n' > b64.txt
printf 'aGVsbG8*d29y' > b64_bad.txt
printf 'aGVsbG8' > b64_short.txt
printf 'aGVsbG8=aGVs\naGVsbA==\naGVz\n' > b64_pads.txt
printf 'aGVs\r\nbG8=\n' > b64_cr.txt
printf 'aGVs====' > b64_pad_bad.txt
printf 'aG=x' > b64_pad_mid.txt
printf 'NBSWY3DPEB3W64TMMQ======\n' > b32.txt
printf 'NBSWY3DP*' > b32_bad.txt
printf 'NBSWY3DPNB' > b32_short.txt
printf 'NB======NBSW====NBSWY===NBSWY3D=\n' > b32_pads.txt
printf 'NBSWY=AA' > b32_pad_bad.txt
printf 'nbswy3dp' > b32_lower.txt
base64 big.txt > big.b64
base32 bytes.bin > bytes.b32
run base64_file     $none base64 a.txt
run base64_stdin    big.txt base64
run base64_bytes    $none base64 bytes.bin
run base64_empty    $none base64 empty.txt
run base64_long     $none base64 long_line.txt
run base64_wrap     $none base64 -w 4 a.txt
run base64_wrap1    $none base64 -w1 partial.txt
run base64_wrap0    $none base64 -w 0 big.txt
run base64_wrap_long $none base64 --wrap=7 bytes.bin
run base64_wrap_short_name $none base64 --w 9 a.txt
run base64_wrap_huge $none base64 -w 99999999999999999999999 a.txt
run base64_wrap_space $none base64 -w ' +3' a.txt
run base64_wrap_minus0 $none base64 -w -0 a.txt
run base64_wrap_last $none base64 -w 3 -w 5 a.txt
run base64_option_after $none base64 a.txt -w 2
run base64_cluster  $none base64 -dw5 b64.txt
run base64_dash     a.txt base64 -
run base64_dashdash $none base64 -- a.txt
run base64_decode   $none base64 -d b64.txt
run base64_decode_big $none base64 --decode big.b64
run base64_decode_stdin b64.txt base64 -d
run base64_decode_pads $none base64 -d b64_pads.txt
run base64_decode_bad $none base64 -d b64_bad.txt
run base64_decode_short $none base64 -d b64_short.txt
run base64_decode_cr $none base64 -d b64_cr.txt
run base64_decode_pad_bad $none base64 -d b64_pad_bad.txt
run base64_decode_pad_mid $none base64 -d b64_pad_mid.txt
run base64_decode_text $none base64 -d a.txt
run base64_decode_empty $none base64 -d empty.txt
run base64_garbage  $none base64 -di b64_bad.txt
run base64_garbage_cr $none base64 -d --ignore-garbage b64_cr.txt
run base64_missing  $none base64 missing.txt
run base64_folder   $none base64 folder
run base64_folder_d $none base64 -d folder
run base64_extra    $none base64 a.txt b.txt
run base64_extra_dash $none base64 - -
run base64_bad_wrap $none base64 -w x a.txt
run base64_negative_wrap $none base64 -w -1 a.txt
run base64_empty_wrap $none base64 -w '' a.txt
run base64_no_wrap  $none base64 -w
run base64_long_no_wrap $none base64 --wrap
run base64_bad_option $none base64 -x
run base64_bad_long $none base64 --bogus
run base64_decode_value $none base64 --decode=x a.txt
run base32_file     $none base32 a.txt
run base32_stdin    big.txt base32
run base32_bytes    $none base32 -w 7 bytes.bin
run base32_wrap0    $none base32 -w0 partial.txt
run base32_decode   $none base32 -d b32.txt
run base32_decode_bytes $none base32 -d bytes.b32
run base32_decode_pads $none base32 -d b32_pads.txt
run base32_decode_bad $none base32 -d b32_bad.txt
run base32_decode_short $none base32 -d b32_short.txt
run base32_decode_pad_bad $none base32 -d b32_pad_bad.txt
run base32_decode_lower $none base32 -d b32_lower.txt
run base32_garbage  $none base32 -di b32_bad.txt
run base32_missing  $none base32 missing.txt
run base32_extra    $none base32 a b
run base32_bad_option $none base32 -q
head -c 55 big.txt > b55.txt
head -c 56 big.txt > b56.txt
head -c 63 big.txt > b63.txt
head -c 64 big.txt > b64n.txt
head -c 65 big.txt > b65.txt
head -c 119 big.txt > b119.txt
head -c 120 big.txt > b120.txt
head -c 65600 big.txt > b65600.txt
printf 'x' > 'back\slash.txt'
printf 'y' > "$(printf 'new\nline.txt')"
printf 'z' > "$(printf 'cr\rname.txt')"
run md5sum_file     $none md5sum a.txt
run md5sum_files    $none md5sum a.txt bytes.bin empty.txt big.txt long_line.txt
run md5sum_blocks   $none md5sum b55.txt b56.txt b63.txt b64n.txt b65.txt b119.txt b120.txt b65600.txt
run md5sum_stdin    big.txt md5sum
run md5sum_dash     a.txt md5sum - a.txt -
run md5sum_binary   $none md5sum -b a.txt
run md5sum_text     $none md5sum -bt a.txt
run md5sum_tag      $none md5sum --tag a.txt
run md5sum_tag_binary $none md5sum -t --tag a.txt
run md5sum_escaped  $none md5sum 'back\slash.txt' "$(printf 'new\nline.txt')" "$(printf 'cr\rname.txt')"
run md5sum_escaped_tag $none md5sum --tag 'back\slash.txt'
run md5sum_zero     $none md5sum -z 'back\slash.txt' a.txt
run md5sum_dashdash $none md5sum -- a.txt
run md5sum_missing  $none md5sum missing.txt a.txt
run md5sum_folder   $none md5sum folder
run md5sum_locked   $none md5sum locked.txt
run md5sum_empty_name $none md5sum ''
run md5sum_bad_option $none md5sum -x
run md5sum_bad_long $none md5sum --bogus
run md5sum_ambiguous $none md5sum --s a.txt
run md5sum_long_value $none md5sum --binary=1 a.txt
run md5sum_tag_text $none md5sum --tag -t a.txt
run md5sum_quiet_alone $none md5sum --quiet a.txt
run md5sum_status_alone $none md5sum --status a.txt
run md5sum_warn_alone $none md5sum -w a.txt
run md5sum_strict_alone $none md5sum --strict a.txt
run md5sum_missing_alone $none md5sum --ignore-missing a.txt
run md5sum_check_tag $none md5sum -c --tag a.txt
run md5sum_check_binary $none md5sum -c -b a.txt
run md5sum_check_zero $none md5sum -cz a.txt
md5sum a.txt big.txt 'back\slash.txt' "$(printf 'new\nline.txt')" > sums.md5
printf 'garbage line\n\n# a comment\n' >> sums.md5
md5sum --tag bytes.bin b55.txt >> sums.md5
printf '%s  missing.txt\n%s  folder\n' "$(md5sum < empty.txt | cut -c1-32)" "$(md5sum < empty.txt | cut -c1-32)" > broken.md5
printf '%s  a.txt\r\n' "$(md5sum < big.txt | cut -c1-32)" >> broken.md5
md5sum a.txt | tr a-f A-F > upper.md5
printf '%s a.txt\n%s b55.txt\n' "$(md5sum < a.txt | cut -c1-32)" "$(md5sum < b55.txt | cut -c1-32)" > reversed.md5
printf '%s  a.txt\n%s b55.txt\n' "$(md5sum < a.txt | cut -c1-32)" "$(md5sum < b55.txt | cut -c1-32)" > mixed.md5
printf '%s  -\n' "$(md5sum < a.txt | cut -c1-32)" > dash.md5
printf '\\%s  bad\\qescape\n%s *a.txt' "$(md5sum < a.txt | cut -c1-32)" "$(md5sum < a.txt | cut -c1-32)" > odd.md5
run md5sum_check    $none md5sum -c sums.md5
run md5sum_check_stdin sums.md5 md5sum -c
run md5sum_check_quiet $none md5sum --quiet -c sums.md5 broken.md5
run md5sum_check_status $none md5sum --status -c broken.md5
run md5sum_check_warn $none md5sum -w -c sums.md5
run md5sum_check_strict $none md5sum --strict -c sums.md5
run md5sum_check_broken $none md5sum -c broken.md5
run md5sum_check_ignore $none md5sum --ignore-missing -c broken.md5
run md5sum_check_none $none md5sum --ignore-missing -c dash.md5
run md5sum_check_upper $none md5sum -c upper.md5
run md5sum_check_reversed $none md5sum -c reversed.md5
run md5sum_check_mixed $none md5sum -cw mixed.md5
run md5sum_check_dash_stdin dash.md5 md5sum -c
run md5sum_check_dash $none md5sum -c dash.md5
run md5sum_check_odd $none md5sum --warn -c odd.md5
run md5sum_check_text $none md5sum -c a.txt
run md5sum_check_missing $none md5sum -c missing.txt sums.md5
run md5sum_check_folder $none md5sum -c folder
run md5sum_check_empty $none md5sum -c empty.txt
run sha1sum_files   $none sha1sum a.txt bytes.bin empty.txt big.txt long_line.txt
run sha1sum_blocks  $none sha1sum b55.txt b56.txt b63.txt b64n.txt b65.txt b119.txt b120.txt b65600.txt
run sha1sum_stdin   big.txt sha1sum
run sha1sum_tag     $none sha1sum --tag -b a.txt
run sha1sum_missing $none sha1sum missing.txt folder a.txt
sha1sum a.txt big.txt > sums.sha1
sha1sum --tag bytes.bin >> sums.sha1
run sha1sum_check   $none sha1sum -c sums.sha1
run sha1sum_check_md5 $none sha1sum -c sums.md5
run sha256sum_files $none sha256sum a.txt bytes.bin empty.txt big.txt long_line.txt
run sha256sum_blocks $none sha256sum b55.txt b56.txt b63.txt b64n.txt b65.txt b119.txt b120.txt b65600.txt
run sha256sum_stdin big.txt sha256sum
run sha256sum_tag   $none sha256sum --tag a.txt 'back\slash.txt'
run sha256sum_missing $none sha256sum missing.txt
sha256sum a.txt big.txt > sums.sha256
sha256sum --tag b55.txt >> sums.sha256
printf 'x' >> b55.txt
run sha256sum_check $none sha256sum -c sums.sha256
run sha256sum_bad_long $none sha256sum --t a.txt
limit md5sum_long_list 'longer than 65536 bytes' $none md5sum -c long_line.txt
# (end of base64, base32, md5sum, sha1sum, sha256sum)

# factor, split
printf '6 7\n  8\t9\n\n10\n+11 0012\n' > numbers.txt
printf '4 x 9\n-3\n1x 10\n\n' > bad_numbers.txt
printf '12' > number_partial.txt
seq 999999999999990000 999999999999990150 > big_numbers.txt
seq 26 > seq26.txt
seq 700 > seq700.txt
run factor_small    $none factor 0 1 2 3 4 5 6 12 97 100 1001
run factor_plus     $none factor +12 ' 7' 0012 '  +0' 000000000000000000000000000017
run factor_exponents $none factor -h 1024 360 97 1 0
run factor_exponents_long $none factor 360 --exponents
run factor_exponents_short $none factor --exp 72
run factor_large    $none factor 999999999999999989 1000000016000000063 4611686018427387903 4611686014132420609 4611685975477714963 4611686018427387847
run factor_squares  $none factor -h 1000000014000000049 4611686014132420609 1152921504606846976
run factor_stdin    numbers.txt factor
run factor_stdin_bad bad_numbers.txt factor
run factor_stdin_partial number_partial.txt factor
run factor_stdin_big big_numbers.txt factor
run factor_stdin_empty $none factor
run factor_bad      $none factor 4 x 9
run factor_empty_word $none factor ''
run factor_trailing $none factor '7 '
run factor_dashdash $none factor -- -5 6
run factor_dash     $none factor -
run factor_bad_option $none factor -x
run factor_negative $none factor -12
run factor_bad_long $none factor --bogus 3
run factor_option_after $none factor 12 -h 8
limit factor_too_large 'the largest number this factor takes' $none factor 4611686018427387904
show='for f in *; do echo "== $f"; cat "$f"; done'
scripted split_default split '$t ../big.txt; echo "status $?"; ls; wc -l x*'
scripted split_lines split '$t -l 3 ../twelve.txt; echo "status $?"; '"$show"
scripted split_lines_joined split '$t -l5 ../twelve.txt pre; '"$show"
scripted split_bytes split '$t -b 5 ../twelve.txt; '"$show"
scripted split_bytes_big split '$t -b 1K ../big.txt; ls | wc -l; cat x* | cmp - ../big.txt; wc -c xaa; $t -b 2KB ../big.txt y; ls y* | wc -l; wc -c yaa'
scripted split_binary split '$t -b 3 ../bytes.bin; '"$show"
scripted split_partial split '$t -l 1 ../partial.txt ../a.txt; echo "status $?"; '"$show"
scripted split_long_line split '$t -l 1 ../long_line.txt; ls; cmp xaa ../long_line.txt; $t -b 65536 ../long_line.txt y; wc -c y*'
scripted split_numeric split '$t -d -l 2 ../twelve.txt; ls'
scripted split_hex  split '$t -x -l 2 ../seq700.txt; ls | sed -n "1p;10,12p;16,17p;255,256p"; ls | wc -l'
scripted split_widen split '$t -l 1 ../seq700.txt; ls | sed -n "649,652p;699,700p"; ls | wc -l; cat xyz xzaaa xzaax'
scripted split_widen_numeric split '$t -d -l 1 ../seq700.txt; ls | sed -n "89,92p;699,700p"; ls | wc -l; cat x9000'
scripted split_suffix_length split '$t -a 3 -l 4 ../twelve.txt; ls; $t -a 1 -l 1 ../seq26.txt p; echo "status $?"; ls p* | wc -l; $t -a 0 -l 5 ../twelve.txt q; ls q*'
scripted split_exhausted split '$t -a 1 -l 1 ../seq700.txt; echo "status $?"; ls | wc -l; cat xz'
scripted split_exhausted_numeric split '$t -d -a 2 -l 6 ../seq700.txt; echo "status $?"; ls | wc -l; cat x99'
scripted split_additional split '$t -l 5 --additional-suffix=.txt ../twelve.txt; $t -l 5 --additional-suffix= ../twelve.txt y; $t -l 5 --additional-suffix .z ../twelve.txt z; ls'
scripted split_stdin split 'printf "a\nb\nc" | $t -l 2 - p; echo "status $?"; '"$show"
scripted split_stdin_default split 'printf "a\nb\n" | $t; '"$show"
scripted split_empty split '$t ../empty.txt; echo "status $?"; ls | wc -l'
scripted split_old  split 'seq 10 | $t -3; ls; seq 10 | $t -3 -4 y; ls y*; seq 10 | $t -34 z; ls z*; seq 10 | $t -d3 w; ls w*'
scripted split_long_opts split '$t --lines=4 ../twelve.txt a; $t --bytes 6 ../twelve.txt b; $t --suffix-length=1 --numeric-suffixes -l 5 ../twelve.txt c; $t --hex-suffixes --addi=.z -l 6 ../twelve.txt d; ls'
scripted split_ignored split '$t -e -u -l 6 ../twelve.txt; $t --elide --unbuffered -l 6 ../twelve.txt y; ls'
scripted split_option_after split '$t ../twelve.txt -l 6 pre; ls; $t -l 6 -- ../twelve.txt q; ls q*'
scripted split_size_forms split 'for s in b 3K KiB 2kB 1KD 1MB 1E 1Q 99999999999999999999 " 7000" +9000; do rm -f x*; $t -b "$s" ../big.txt; echo "$s: $(ls | wc -l) $(wc -c < xaa)"; done'
scripted split_huge_count split 'seq 5 | $t -l 99999999999999999999999; ls; seq 5 | $t -l " +2" y; ls y*; seq 5 | $t -99999999999999999999999 z; ls z*'
scripted split_dash_prefix split 'seq 3 | $t -l 1 - -; ls'
scripted split_create_fails split '$t -l 1 ../a.txt missing/x; echo "status $?"'
run split_missing   $none split missing.txt
run split_folder    $none split folder
run split_bad_lines $none split -l x a.txt
run split_zero_lines $none split -l 0 a.txt
run split_negative  $none split -l -3 a.txt
run split_negative_huge $none split -l -99999999999999999999 a.txt
run split_lines_suffix $none split -l 3K a.txt
run split_bad_bytes $none split -b 1x a.txt
run split_block_second $none split -b 1bB a.txt
run split_half_suffix $none split -b 1Ki a.txt
run split_empty_bytes $none split -b '' a.txt
run split_lowercase_g $none split -b 1g a.txt
run split_zero_bytes $none split -b 0 a.txt
run split_overflow_bad $none split -b 99999999999999999999x a.txt
run split_two_ways  $none split -l 3 -b 4 a.txt
run split_two_lines $none split -l 3 -l 4 a.txt
run split_digits_then_l $none split -3 -l 4 a.txt
run split_l_then_digits $none split -l 4 -3 a.txt
run split_digits_zero $none split -0 a.txt
run split_zero_extra $none split -00 a b c
run split_bad_suffix_length $none split -a x a.txt
run split_negative_suffix_length $none split -a -1 a.txt
run split_huge_suffix_length $none split -a 99999999999999999999 a.txt
run split_additional_slash $none split --additional-suffix=a/b a.txt
run split_extra     $none split a.txt p q
run split_bad_option $none split -q
run split_bad_long  $none split --bogus
run split_ambiguous $none split --l 3 a.txt
run split_no_value  $none split -l
run split_no_value_a $none split -a
run split_long_no_value $none split --lines
run split_long_value $none split --unbuffered=1 a.txt
limit split_long_suffix 'static memory limit' $none split -a 5000 a.txt
# (end of factor, split)

# sort
printf 'banana 3\napple 10\ncherry 2\napple 2\nBanana 1\n\n  date 5\nelder\t7\napple 10\n' > fruits.txt
printf '10\n9\n-1\n-0\n0\n+5\n.5\n0.50\n1e3\n abc\n\t3\n-\n-2.5\n-10\n007\n1.25\n1.3\n-.5\n.\n' > sort_numbers.txt
printf 'b:2:x\na:10:y\nc:1:z\na:2:w\nb:10:v\n:3:u\nb:2:a\n' > colons.txt
yes | head -n 1100000 > many_lines.txt
run sort_default    $none sort fruits.txt
run sort_stdin      fruits.txt sort
run sort_files      $none sort fruits.txt a.txt partial.txt twelve.txt partial.txt
run sort_big        $none sort big.txt
run sort_big_stdin  big.txt sort -r
run sort_bytes      $none sort bytes.bin spaces.txt
run sort_empty      $none sort empty.txt
run sort_long_line  $none sort long_line.txt a.txt
run sort_reverse    $none sort -r fruits.txt
run sort_numeric    $none sort -n sort_numbers.txt
run sort_numeric_r  $none sort -nr sort_numbers.txt
run sort_numeric_big $none sort -n -k 2 big.txt
run sort_unique     $none sort -u dups.txt fruits.txt
run sort_unique_n   $none sort -un sort_numbers.txt
run sort_key        $none sort -k2 fruits.txt
run sort_key_n      $none sort -k2n fruits.txt
run sort_key_range  $none sort -k 2,2n fruits.txt
run sort_key_chars  $none sort -k1.2,1.3 fruits.txt
run sort_key_blanks $none sort -k2b fruits.txt
run sort_key_end_b  $none sort -k1,1.2b fruits.txt
run sort_blanks     $none sort -b fruits.txt
run sort_tab        $none sort -t: -k2,2n colons.txt
run sort_tab_apart  $none sort -t : -k3 colons.txt
run sort_tab_keys   $none sort -t: -k1,1 -k2,2nr colons.txt
run sort_tab_empty_field $none sort -t: -k1,1 -s colons.txt
run sort_unique_key $none sort -u -k1,1 fruits.txt
run sort_stable     $none sort -s -k1,1 fruits.txt
run sort_inherit    $none sort -n -k2 fruits.txt
run sort_key_own    $none sort -r -k2,2n -k1 fruits.txt
run sort_reverse_key $none sort -k1,1r -k2n fruits.txt
run sort_long_opts  $none sort --numeric-sort --reverse --key=2 fruits.txt
run sort_long_tab   $none sort --field-separator=: --key 2,2 --unique colons.txt
run sort_long_short $none sort --rev --stable -k1,1 fruits.txt
run sort_dash       fruits.txt sort a.txt - twelve.txt
run sort_dashdash   $none sort -- fruits.txt
run sort_option_after $none sort fruits.txt -r
run sort_letters    $none sort -nrk2 fruits.txt
run sort_key_spaces $none sort -k ' +2' fruits.txt
run sort_huge_field $none sort -k 99999999999999999999 fruits.txt
scripted sort_nul_tab sort 'printf "a\0b\nb\0a\nc\0\n" | $t -t "\0" -k2 | od -c'
scripted sort_output sort '$t -o out.txt ../fruits.txt; echo "status $?"; cat out.txt; cp ../fruits.txt f.txt; $t -n -k2 -o f.txt f.txt; cat f.txt; $t -o same.txt -o same.txt ../a.txt; cat same.txt'
run sort_full       $none sort -o /dev/full a.txt
run sort_full_big   $none sort -o /dev/full big.txt
run sort_bad_output $none sort -o missing/x.txt a.txt
run sort_missing    $none sort a.txt missing.txt
run sort_folder     $none sort folder
run sort_locked     $none sort a.txt locked.txt
run sort_space_name $none sort 'no such.txt'
run sort_bad_option $none sort -x a.txt
run sort_bad_long   $none sort --bogus a.txt
run sort_ambiguous  $none sort --s a.txt
run sort_long_value $none sort --reverse=x a.txt
run sort_long_needs $none sort a.txt --key
run sort_no_key     $none sort -k
run sort_key_zero   $none sort -k0 a.txt
run sort_key_offset $none sort -k1.0 a.txt
run sort_key_end_zero $none sort -k1,0 a.txt
run sort_key_bad    $none sort -kx a.txt
run sort_key_bad_dot $none sort -k1.x a.txt
run sort_key_bad_end $none sort -k1,x a.txt
run sort_key_no_end_byte $none sort -k1,2. a.txt
run sort_key_negative $none sort -k -1 a.txt
run sort_key_stray  $none sort -k1y a.txt
run sort_empty_tab  $none sort -t '' a.txt
run sort_long_tab_value $none sort -t ab a.txt
run sort_tabs_clash $none sort -t: -t, a.txt
run sort_two_outputs $none sort -o x.txt -o y.txt a.txt
limit_status=2 limit sort_text_limit 'static memory limit' /dev/zero sort
limit_status=2 limit sort_line_limit 'static memory limit' many_lines.txt sort
# (end of sort)

# basenc
# Big inputs: 100000 bytes (whole groups of 4 for Z85, over three of
# GNU's 30720-byte blocks), and each encoding of it and of bytes.bin.
head -c 100000 big.txt > big4.txt
for k in base64 base64url base32 base32hex base16 base2msbf base2lsbf z85; do
    basenc --$k big4.txt > big4.$k
    [ $k = z85 ] || basenc --$k bytes.bin > bytes.$k
done
printf 'aGVsbG8-_w==\naGVs\n' > url.txt
printf 'aGVsbG8-_w==\naGVs+bG8=\n' > url_plus.txt
printf 'aGVsbG8gd29y*bGQ=\n' > url_star.txt
printf 'aGVsbG8gd29y*bGQ=/\n' > url_star_slash.txt
printf 'aGVsbA=x' > url_pad_bad.txt
# A `+` as the last byte of GNU's first block, and as the first of the second.
{ head -c 5599 big4.base64url; printf '+'; } > url_edge_in.txt
{ head -c 5600 big4.base64url; printf '+'; } > url_edge_out.txt
# A `*` in the fourth block, a `/` in the sixth.
{ head -c 20000 big4.base64url; printf '*'; head -c 10000 big4.base64url; printf '/\n'; } > url_late.txt
printf '07ID8OR7EAKI2===\n' > b32h.txt
printf 'WWWWWWWW' > b32h_after_v.txt
printf 'D1IMOR3F*' > b32h_bad.txt
printf 'D1======D1IG====' > b32h_pads.txt
printf '68656C\n6C6F0A' > hex.txt
printf '68656c6c6f' > hex_lower.txt
printf '68656C6C6F0' > hex_odd.txt
printf '6865=6C' > hex_pad.txt
printf '68 65\t6C' > hex_spaces.txt
printf '0110100001101001\n00001010\n' > bits.txt
printf '01101000012' > bits_bad.txt
printf '0110100001' > bits_short.txt
printf 'HelloWorld\n' > z85.txt
printf 'HelloWorl' > z85_short.txt
printf 'Hello%%%%%%%%%%' > z85_overflow.txt
printf 'Hello~orld' > z85_bad.txt
printf 'Hello World' > z85_space.txt
head -c 30721 big.txt > z85_block1.txt
head -c 30719 big.txt > z85_block0.txt
head -c 61440 big.txt > z85_blocks.txt
for k in base64 base64url base32 base32hex base16 base2msbf base2lsbf; do
    run basenc_$k        $none basenc --$k a.txt
    run basenc_${k}_bytes $none basenc --$k bytes.bin
    run basenc_${k}_empty $none basenc --$k empty.txt
    run basenc_${k}_big  big4.txt basenc --$k
    run basenc_${k}_decode $none basenc --$k -d bytes.$k
    run basenc_${k}_decode_big big4.$k basenc -d --$k
    run basenc_${k}_decode_empty $none basenc --$k -d empty.txt
    run basenc_${k}_decode_text $none basenc --$k -d a.txt
    run basenc_${k}_garbage $none basenc --$k -di a.txt
    run basenc_${k}_garbage_bytes $none basenc --$k -di bytes.bin
done
run basenc_z85       $none basenc --z85 z85_space.txt
run basenc_z85_four  $none basenc --z85 partial.txt
run basenc_z85_empty $none basenc --z85 empty.txt
run basenc_z85_big   big4.txt basenc --z85
run basenc_z85_blocks $none basenc --z85 -w 0 z85_blocks.txt
run basenc_z85_odd   $none basenc --z85 a.txt
run basenc_z85_block1 $none basenc --z85 z85_block1.txt
run basenc_z85_block1_wrap0 $none basenc --z85 -w0 z85_block1.txt
run basenc_z85_block0 $none basenc --z85 z85_block0.txt
run basenc_z85_decode $none basenc --z85 -d z85.txt
run basenc_z85_decode_big big4.z85 basenc --z85 -d
run basenc_z85_decode_empty $none basenc --z85 -d empty.txt
run basenc_z85_decode_short $none basenc --z85 -d z85_short.txt
run basenc_z85_decode_overflow $none basenc --z85 -d z85_overflow.txt
run basenc_z85_decode_bad $none basenc --z85 -d z85_bad.txt
run basenc_z85_decode_space $none basenc --z85 -d z85_space.txt
run basenc_z85_garbage $none basenc --z85 -di z85_space.txt
run basenc_z85_garbage_zero $none basenc --z85 -di bytes.bin
run basenc_wrap      $none basenc --base16 -w 5 a.txt
run basenc_wrap0     $none basenc --base2lsbf -w0 a.txt
run basenc_wrap_long $none basenc --wrap=7 --z85 z85_space.txt
run basenc_wrap1     $none basenc --base32hex -w1 partial.txt
run basenc_wrap_huge $none basenc --base64url -w 99999999999999999999 a.txt
run basenc_last_wins $none basenc --base16 --base2lsbf a.txt
run basenc_last_wins_d $none basenc --base2msbf --base64 -d b64.txt
run basenc_short_names $none basenc --base64u --base32h --z a.txt
run basenc_dash      a.txt basenc --base32 -
run basenc_dashdash  $none basenc --base16 -- a.txt
run basenc_option_after $none basenc a.txt --base16 -w 3
run basenc_url       $none basenc --base64url -d url.txt
run basenc_url_plus  $none basenc --base64url -d url_plus.txt
run basenc_url_star  $none basenc --base64url -d url_star.txt
run basenc_url_star_slash $none basenc --base64url -d url_star_slash.txt
run basenc_url_pad_bad $none basenc --base64url -d url_pad_bad.txt
run basenc_url_garbage $none basenc --base64url -di url_plus.txt
run basenc_url_edge_in $none basenc --base64url -d url_edge_in.txt
run basenc_url_edge_out $none basenc --base64url -d url_edge_out.txt
run basenc_url_late  $none basenc --base64url -d url_late.txt
run basenc_url_late_stdin url_late.txt basenc --base64url -d
run basenc_url_standard $none basenc --base64url -d b64_pads.txt
run basenc_b64_pads  $none basenc --base64 -d b64_pads.txt
run basenc_b64_bad   $none basenc --base64 -d b64_bad.txt
run basenc_b64_short $none basenc --base64 -d b64_short.txt
run basenc_b32h      $none basenc --base32hex -d b32h.txt
run basenc_b32h_after_v $none basenc --base32hex -d b32h_after_v.txt
run basenc_b32h_after_v_i $none basenc --base32hex -di b32h_after_v.txt
run basenc_b32h_bad  $none basenc --base32hex -d b32h_bad.txt
run basenc_b32h_pads $none basenc --base32hex -d b32h_pads.txt
run basenc_b32h_standard $none basenc --base32hex -d b32.txt
run basenc_b32_pads  $none basenc --base32 -d b32_pads.txt
run basenc_b32_pad_bad $none basenc --base32 -d b32_pad_bad.txt
run basenc_hex       $none basenc --base16 -d hex.txt
run basenc_hex_lower $none basenc --base16 -d hex_lower.txt
run basenc_hex_odd   $none basenc --base16 -d hex_odd.txt
run basenc_hex_pad   $none basenc --base16 -d hex_pad.txt
run basenc_hex_pad_i $none basenc --base16 -di hex_pad.txt
run basenc_hex_spaces $none basenc --base16 -d hex_spaces.txt
run basenc_hex_spaces_i $none basenc --base16 -di hex_spaces.txt
run basenc_bits      $none basenc --base2msbf -d bits.txt
run basenc_bits_lsbf $none basenc --base2lsbf -d bits.txt
run basenc_bits_bad  $none basenc --base2msbf -d bits_bad.txt
run basenc_bits_short $none basenc --base2lsbf -d bits_short.txt
run basenc_bits_garbage $none basenc --base2msbf -di bits_bad.txt
run basenc_no_encoding $none basenc a.txt
run basenc_no_encoding_d $none basenc -d
run basenc_no_encoding_extra $none basenc a.txt b.txt
run basenc_bad_wrap  $none basenc --base16 -w x a.txt
run basenc_bad_wrap_first $none basenc -w -1
run basenc_empty_wrap $none basenc --base2msbf --wrap= a.txt
run basenc_no_wrap   $none basenc --base16 -w
run basenc_long_no_wrap $none basenc --base16 --wrap
run basenc_extra     $none basenc --base16 a.txt b.txt
run basenc_missing   $none basenc --base32 missing.txt
run basenc_missing_d $none basenc --z85 -d missing.txt
run basenc_folder    $none basenc --base16 folder
run basenc_folder_d  $none basenc --base2lsbf -d folder
run basenc_bad_option $none basenc --base16 -x
run basenc_bad_long  $none basenc --base16 --bogus
run basenc_ambiguous3 $none basenc --base3 a.txt
run basenc_ambiguous6 $none basenc --base6
run basenc_ambiguous2 $none basenc --base2 a.txt
run basenc_ambiguous $none basenc --base
run basenc_ambiguous_b $none basenc --b=1
run basenc_encoding_value $none basenc --base64=x a.txt
run basenc_z85_value $none basenc --z85=1 a.txt
run basenc_decode_value $none basenc --base16 --decode=x hex.txt
# (end of basenc)

# pr
# A header needs a date: GNU writes the file's time (or the current time
# for standard input), which Lane can't read yet, so the cases with
# headers give `-D` a format of fixed text, which GNU writes as it is.
printf 'one\ftwo\n\fthree\n\f\ffour\nfive\f\nsix\fseven' > feeds.txt
printf 'a\nb\nc\n\f\nd\ne\nf\n\fg\nh\n' > full_feed.txt
printf '\fa\nb\n\f' > feed_first.txt
# Not a page range to GNU (the last page is before the first): a file.
printf 'plus\n' > '+3:2'
run pr_omit         $none pr -t a.txt
run pr_omit_stdin   a.txt pr -t
run pr_fixed_date   $none pr -D fixed a.txt
run pr_stdin_header a.txt pr -D today
run pr_files        partial.txt pr -D 'a date' a.txt - twelve.txt
run pr_big          $none pr -D date big.txt
run pr_big_omit     big.txt pr -t
run pr_length       $none pr -D d -l 15 twelve.txt
run pr_length_11    $none pr -D d -l 11 twelve.txt
run pr_length_short $none pr -l 10 twelve.txt
run pr_length_3     $none pr -l 3 twelve.txt feeds.txt
run pr_length_omit  $none pr -t -l 5 twelve.txt
run pr_spaced_length $none pr -t -l ' +5' twelve.txt
run pr_width        $none pr -D date -w 40 -h 'A title' -l 12 a.txt
run pr_narrow       $none pr -D date -w 10 -h 'longer than the page' -l 12 a.txt
run pr_header_empty $none pr -D '' -h '' -l 12 a.txt
run pr_date_escapes $none pr -D 'a%%b%nc%td%' -l 12 a.txt
run pr_header_bytes $none pr -D $'\x01x' -h $'t\ti\xe9\x7f' -l 12 a.txt
run pr_feeds        $none pr -D d -l 14 feeds.txt
run pr_feeds_omit   $none pr -t feeds.txt
run pr_feeds_T      $none pr -T feeds.txt
run pr_feeds_short  $none pr -l 4 feeds.txt
run pr_feeds_number $none pr -t -n feeds.txt
run pr_feed_first   $none pr -D d -l 13 feed_first.txt
run pr_feed_first_omit $none pr -t feed_first.txt
run pr_full_feed    $none pr -D d -l 13 full_feed.txt
run pr_full_feed_omit $none pr -t -l 3 full_feed.txt
run pr_full_feed_T  $none pr -T -l 3 full_feed.txt
run pr_spaces       $none pr -D d -l 20 spaces.txt
run pr_empty        $none pr -D d empty.txt
run pr_empty_no_date $none pr empty.txt
run pr_partial      $none pr -D d -l 12 partial.txt
run pr_partial_omit $none pr -t partial.txt
run pr_number       $none pr -t -n twelve.txt
run pr_number_sep   $none pr -t -n:3 big.txt
run pr_number_width $none pr -D d -l 15 -n2 twelve.txt
run pr_number_first $none pr -t -n -N -3 a.txt twelve.txt
run pr_number_long  $none pr -t --number-lines=.4 --first-line-number=98 twelve.txt
run pr_number_space $none pr -t '-n 1' a.txt
run pr_double       $none pr -D d -d -l 16 twelve.txt
run pr_double_odd   $none pr -D d -d -l 15 feeds.txt
run pr_double_omit  $none pr -t -d partial.txt a.txt feeds.txt
run pr_form_feed    $none pr -D d -f -l 15 twelve.txt feed_first.txt
run pr_indent       $none pr -D d -o 3 -n -l 14 spaces.txt
run pr_indent_omit  $none pr -t -o 2 feeds.txt
run pr_show_v       $none pr -t -v bytes.bin spaces.txt
run pr_show_c       $none pr -t -c bytes.bin spaces.txt
run pr_show_both    $none pr -t -c -v bytes.bin
run pr_long_opts    $none pr --omit-header --double-space --length=5 twelve.txt
run pr_long_header  $none pr --date-format fixed --header=T --length 12 --indent=1 a.txt
run pr_long_shown   $none pr --omit-pag --show-c --no-file-w --form-feed bytes.bin missing.txt
run pr_options_after $none pr a.txt -t
run pr_clustered    $none pr -tn3 -dl7 twelve.txt
run pr_value_joined $none pr -Dfixed -hT -l12 -w30 a.txt
run pr_long_line    $none pr -t long_line.txt
run pr_bytes        $none pr -D d -l 12 bytes.bin
run pr_missing      $none pr -t missing.txt a.txt
run pr_missing_quiet $none pr -t -r missing.txt a.txt
run pr_folder       $none pr -t a.txt folder twelve.txt
run pr_locked       $none pr -t locked.txt a.txt
run pr_space_name   $none pr -D d -l 12 'with space.txt' 'no such.txt'
run pr_dashes       $none pr -t -- -t
run pr_dash_twice   a.txt pr -t - a.txt -
run pr_exact_pages  $none pr -D d -l 16 twelve.txt
run pr_number_cut   $none pr -t -n3 -N -1005 twelve.txt
run pr_plus_bad     a.txt pr -t +x
run pr_plus_alone   a.txt pr -t +
run pr_plus_zero    $none pr -t +0 a.txt
run pr_plus_file    $none pr -t +5x
run pr_plus_negative $none pr -t +-3
run pr_plus_no_last $none pr -t +2:
run pr_plus_bad_last $none pr -t +2:3x
run pr_plus_backward $none pr -t +3:2 a.txt
run pr_plus_after_dashes $none pr -t -- +2 a.txt
run pr_bad_length   $none pr -l x a.txt
run pr_zero_length  $none pr -l 0 a.txt
run pr_huge_length  $none pr -l 99999999999 a.txt
run pr_huger_length $none pr -l 99999999999999999999999 a.txt
run pr_negative_length $none pr -l -5 a.txt
run pr_far_length   $none pr -l -3000000000 a.txt
run pr_bad_width    $none pr -w 0 a.txt
run pr_bad_first    $none pr -N x a.txt
run pr_bad_indent   $none pr -o -1 a.txt
run pr_bad_digits   $none pr -n:x a.txt
run pr_zero_digits  $none pr -n0 a.txt
run pr_huge_digits  $none pr -n99999999999 a.txt
run pr_empty_number $none pr --number-lines= a.txt
run pr_no_argument  $none pr a.txt -l
run pr_long_no_argument $none pr a.txt --length
run pr_long_value   $none pr --omit-header=x a.txt
run pr_bad_option   $none pr -x a.txt
run pr_bad_long     $none pr --bogus a.txt
run pr_ambiguous    $none pr --omit a.txt
limit pr_clock      'no clock' a.txt pr a.txt
limit pr_clock_format 'no clock' a.txt pr -D '%Y' -l 12 a.txt
# (end of pr)

# sha224sum, sha384sum, sha512sum, b2sum
# Blocks of 64 bytes (SHA-224) and 128 (the others): each length is a
# block's edge, or where the length field no longer fits after the end
# marker; 65536 is a whole chunk, so BLAKE2b keeps its last block across
# reads.
for n in 55 56 63 64 65 111 112 119 120 127 128 129 255 256 257 65536 65600; do
    head -c $n big.txt > w$n.txt
done
printf 'before\n' > changed.txt
for t in sha224sum sha384sum sha512sum b2sum; do
    run ${t}_files      $none $t a.txt bytes.bin empty.txt big.txt long_line.txt
    run ${t}_blocks     $none $t w55.txt w56.txt w63.txt w64.txt w65.txt w111.txt w112.txt w119.txt w120.txt w127.txt w128.txt w129.txt
    run ${t}_blocks_big $none $t w255.txt w256.txt w257.txt w65536.txt w65600.txt
    run ${t}_stdin      big.txt $t
    run ${t}_stdin_block w128.txt $t
    run ${t}_stdin_chunk w65536.txt $t -
    run ${t}_stdin_empty $none $t
    run ${t}_dash       a.txt $t - a.txt -
    run ${t}_binary     $none $t -b a.txt
    run ${t}_text       $none $t -bt a.txt
    run ${t}_tag        $none $t --tag a.txt 'back\slash.txt' empty.txt
    run ${t}_tag_text   $none $t --tag -t a.txt
    run ${t}_escaped    $none $t 'back\slash.txt' "$(printf 'new\nline.txt')" "$(printf 'cr\rname.txt')"
    run ${t}_zero       $none $t -z 'back\slash.txt' a.txt
    run ${t}_zero_tag   $none $t -z --tag "$(printf 'new\nline.txt')"
    run ${t}_missing    $none $t missing.txt a.txt
    run ${t}_folder     $none $t folder a.txt
    run ${t}_locked     $none $t locked.txt
    run ${t}_bad_option $none $t -x a.txt
    run ${t}_bad_long   $none $t --bogus a.txt
    run ${t}_ambiguous  $none $t --s a.txt
    run ${t}_long_value $none $t --tag=1 a.txt
    run ${t}_warn_alone $none $t -w a.txt
    run ${t}_check_tag  $none $t -c --tag a.txt
    limit ${t}_long_list 'longer than 65536 bytes' $none $t -c long_line.txt
    # Checksum lists: standard and tagged lines, then ones that fail.
    $t a.txt big.txt w128.txt 'back\slash.txt' "$(printf 'new\nline.txt')" > sums.$t
    $t --tag bytes.bin w111.txt empty.txt >> sums.$t
    $t changed.txt > broken.$t
    printf '%s  missing.txt\n%s  folder\n' "$($t < empty.txt | cut -d' ' -f1)" "$($t < empty.txt | cut -d' ' -f1)" >> broken.$t
    printf '%s  a.txt\r\n' "$($t < a.txt | cut -d' ' -f1)" >> broken.$t
    printf 'not a checksum line\n%s  short.txt\n' "$($t < a.txt | cut -c1-20)" >> broken.$t
    $t --tag a.txt | sed 's/(/ (/' >> broken.$t
    $t a.txt | tr a-f A-F > upper.$t
    printf '%s a.txt\n%s w55.txt\n' "$($t < a.txt | cut -d' ' -f1)" "$($t < w55.txt | cut -d' ' -f1)" > reversed.$t
    printf '%s  -\n' "$($t < a.txt | cut -d' ' -f1)" > dash.$t
    run ${t}_check      $none $t -c sums.$t
    run ${t}_check_stdin sums.$t $t -c
    run ${t}_check_warn $none $t -w -c sums.$t broken.$t
    run ${t}_check_quiet $none $t --quiet -c sums.$t broken.$t
    run ${t}_check_status $none $t --status -c broken.$t
    run ${t}_check_status_ok $none $t --status -c sums.$t
    run ${t}_check_strict $none $t --strict -c sums.$t broken.$t
    run ${t}_check_ignore $none $t --ignore-missing -c broken.$t
    run ${t}_check_none $none $t --ignore-missing -c dash.$t
    run ${t}_check_upper $none $t -c upper.$t
    run ${t}_check_reversed $none $t -c reversed.$t
    run ${t}_check_dash_stdin dash.$t $t -c
    run ${t}_check_md5  $none $t -c sums.md5
    run ${t}_check_text $none $t -c a.txt
    run ${t}_check_missing $none $t -c missing.txt sums.$t
    run ${t}_check_folder $none $t -c folder
    run ${t}_check_empty $none $t -c empty.txt
done
printf 'after\n' > changed.txt
for t in sha224sum sha384sum sha512sum b2sum; do
    run ${t}_check_failed $none $t -c broken.$t
    run ${t}_check_failed_warn $none $t --warn -c broken.$t
done
# Other digests' lists: every line is the wrong length or tag.
run sha224sum_check_sha256 $none sha224sum -c sums.sha256
run sha384sum_check_sha512 $none sha384sum -c sums.sha512sum
run sha512sum_check_sha384 $none sha512sum -cw sums.sha384sum
# b2sum's lengths: `-l` in bits, a multiple of 8 up to 512 (0 is 512),
# and GNU's errors, in the order it reads the options.
run b2sum_l8        $none b2sum -l 8 a.txt w128.txt
run b2sum_l256      $none b2sum -l 256 a.txt big.txt empty.txt
run b2sum_l0        $none b2sum -l 0 a.txt
run b2sum_l512      $none b2sum -l 512 --tag a.txt
run b2sum_l_tag     $none b2sum --tag -l 160 a.txt 'back\slash.txt'
run b2sum_l_joined  $none b2sum -bl16 a.txt
run b2sum_l_long    $none b2sum --length=24 a.txt
run b2sum_l_long_next $none b2sum --len 32 a.txt
run b2sum_l_prefix  $none b2sum --l=40 a.txt
run b2sum_l_after   $none b2sum a.txt -l 48 w129.txt
run b2sum_l_plus    $none b2sum -l +8 a.txt
run b2sum_l_space   $none b2sum -l ' 64' a.txt
run b2sum_l_zeros   $none b2sum -l 0000000000000000000000128 a.txt
run b2sum_l_last    $none b2sum -l 600 -l 8 a.txt
run b2sum_l_stdin   big.txt b2sum -l 384
run b2sum_l_zero_tag $none b2sum -z --tag -l 8 a.txt
run b2sum_l_uneven  $none b2sum -l 7 a.txt
run b2sum_l_octal   $none b2sum -l 010 a.txt
run b2sum_l_over    $none b2sum -l 520 a.txt
run b2sum_l_over_big $none b2sum -l 18446744073709551608 a.txt
run b2sum_l_uneven_big $none b2sum -l 18446744073709551615 a.txt
run b2sum_l_overflow $none b2sum -l 99999999999999999999 a.txt
run b2sum_l_overflow_junk $none b2sum -l 99999999999999999999x a.txt
run b2sum_l_word    $none b2sum -l abc a.txt
run b2sum_l_negative $none b2sum -l -8 a.txt
run b2sum_l_suffix  $none b2sum -l 8x a.txt
run b2sum_l_hex     $none b2sum -l 0x10 a.txt
run b2sum_l_empty   $none b2sum -l '' a.txt
run b2sum_l_long_empty $none b2sum --length= a.txt
run b2sum_l_takes_file $none b2sum -l a.txt
run b2sum_l_missing $none b2sum a.txt -l
run b2sum_l_long_missing $none b2sum a.txt --length
run b2sum_l_over_then_bad $none b2sum -l 600 -x a.txt
run b2sum_l_bad_first $none b2sum -x -l 9 a.txt
run b2sum_l_uneven_first $none b2sum -l 9 -x a.txt
run b2sum_l_over_tag_text $none b2sum -l 600 --tag -t a.txt
run b2sum_l_tag_text $none b2sum -l 8 --tag -t a.txt
run b2sum_l_check_ignored $none b2sum -l 128 -c sums.b2sum
run b2sum_l_check_over $none b2sum -c -l 1024 sums.b2sum
run sha512sum_no_length $none sha512sum -l 8 a.txt
run sha512sum_no_long_length $none sha512sum --length=8 a.txt
# b2sum -c: a standard line's digest has any even number of hex digits
# up to 128; a tag says its length after `-` (as C's strtoumax reads it,
# in base 0) or passes over one byte that isn't `(`.
h512=$(b2sum < a.txt | cut -d' ' -f1)
h256=$(b2sum -l 256 < a.txt | cut -d' ' -f1)
h8=$(b2sum -l 8 < a.txt | cut -d' ' -f1)
{
    b2sum -l 256 a.txt w65.txt
    b2sum -l 8 --tag w55.txt big.txt
    printf '%s  a.txt\n' "$h8"
    printf 'BLAKE2b-0x100 (a.txt) = %s\n' "$h256"
    printf 'BLAKE2b-0400 (a.txt) = %s\n' "$h256"
    printf 'BLAKE2b- +256 (a.txt) = %s\n' "$h256"
    printf 'BLAKE2b-256(a.txt) = %s\n' "$h256"
    printf 'BLAKE2b-512 (a.txt) = %s\n' "$h512"
    printf 'BLAKE2bX(a.txt) = %s\n' "$h512"
    printf 'BLAKE2b  (a.txt) = %s\n' "$h512"
    printf 'BLAKE2b(a.txt) = %s\n' "$h512"
    printf '\\BLAKE2b-8 (back\\\\slash.txt) = %s\n' "$(b2sum -l 8 < 'back\slash.txt' | cut -d' ' -f1)"
} > lengths.b2sum
{
    printf 'BLAKE2b-7 (a.txt) = %s\n' "$h8"
    printf 'BLAKE2b-520 (a.txt) = %s\n' "$h512"
    printf 'BLAKE2b-0 (a.txt) = %s\n' "$h8"
    printf 'BLAKE2b--8 (a.txt) = %s\n' "$h8"
    printf 'BLAKE2b-8x(a.txt) = %s\n' "$h8"
    printf 'BLAKE2b-08 (a.txt) = %s\n' "$h8"
    printf 'BLAKE2b-256 (a.txt) = %s\n' "$h512"
    printf 'BLAKE2b-0x (a.txt) = %s\n' "$h8"
    printf 'BLAKE2b- (a.txt) = %s\n' "$h8"
    printf 'BLAKE2b (a.txt) = %s\n' "$h256"
    printf 'blake2b (a.txt) = %s\n' "$h512"
    printf 'abc  a.txt\n'
    printf '%s0  a.txt\n' "$h512"
    printf '%s00  a.txt\n' "$h512"
    printf '%s  a.txt\n' "${h256}x"
    printf 'ab\n'
    printf 'ab \n'
    printf 'x\n'
} > odd.b2sum
run b2sum_check_lengths $none b2sum -c lengths.b2sum
run b2sum_check_odd $none b2sum -w -c odd.b2sum
run b2sum_check_odd_strict $none b2sum --strict -c odd.b2sum
run b2sum_check_sha512 $none b2sum -c sums.sha512sum
run sha512sum_check_b2sum $none sha512sum -w -c sums.b2sum
# (end of sha224sum, sha384sum, sha512sum, b2sum)

# tsort
printf 'a b\nb c\nc d\n' > chain.txt
printf 'd c\nc b\nb a\n' > chain_back.txt
printf 'top left\ntop right\nleft bottom\nright bottom\n' > diamond.txt
printf 'a a\nb b\nb a\nc c\n' > self_pairs.txt
printf 'a b\na b\nb c\na b\nc d c d\n' > dup_pairs.txt
printf 'a b\nb c\nc a\n' > loop.txt
printf 'a b\nb a\nc d\nd c\ne e\n' > two_loops.txt
printf 'start a\na b\nb c\nc a\nc end\nx y\ny x\nb x\n' > tangled.txt
printf 'p q\nq r\nr s\ns q\nr p\nt u\n' > nested_loops.txt
printf '  a\t\tb \n\n\tc   d\nb\nd\n' > blank_tokens.txt
printf 'a\rb c\vd\fe f\n' > control_tokens.txt
printf 'a\0b c\0d\nc a\0z\n' > nul_tokens.txt
printf 'z y x' > odd.txt
printf 'b a' > tsort_partial.txt
if chosen tsort; then
    awk 'BEGIN { for (i = 0; i < 5000; i++) print i, i + 1 }' > ascending_pairs.txt
    awk 'BEGIN { for (i = 5000; i > 0; i--) print "k" i, "k" (i - 1) }' > descending_pairs.txt
    awk 'BEGIN { srand(7); for (i = 0; i < 40000; i++) { a = int(rand() * 8000); b = a + 1 + int(rand() * 50); print "n" a, "n" b } }' > dag.txt
    awk 'BEGIN { srand(11); for (i = 0; i < 3000; i++) print "v" int(rand() * 400), "v" int(rand() * 400) }' > random_graph.txt
    awk 'BEGIN { for (i = 0; i < 262144; i++) print i, i + 1 }' > many_tokens.txt
    yes 'a b' | head -n 524289 > many_pairs.txt
fi
run tsort_chain     $none tsort chain.txt
run tsort_chain_back $none tsort chain_back.txt
run tsort_diamond   $none tsort diamond.txt
run tsort_self      $none tsort self_pairs.txt
run tsort_duplicates $none tsort dup_pairs.txt
run tsort_loop      $none tsort loop.txt
run tsort_two_loops $none tsort two_loops.txt
run tsort_tangled   $none tsort tangled.txt
run tsort_nested    $none tsort nested_loops.txt
run tsort_blanks    $none tsort blank_tokens.txt
run tsort_controls  $none tsort control_tokens.txt
run tsort_nul       $none tsort nul_tokens.txt
run tsort_partial   $none tsort tsort_partial.txt
run tsort_stdin     diamond.txt tsort
run tsort_dash      loop.txt tsort -
run tsort_dashdash  dup_pairs.txt tsort -- -
run tsort_empty     $none tsort empty.txt
run tsort_empty_stdin $none tsort
run tsort_odd       $none tsort odd.txt
run tsort_odd_stdin odd.txt tsort
run tsort_odd_bytes $none tsort bytes.bin
run tsort_one       $none tsort partial.txt
run tsort_big       $none tsort big.txt
run tsort_ascending $none tsort ascending_pairs.txt
run tsort_descending $none tsort descending_pairs.txt
run tsort_dag       $none tsort dag.txt
run tsort_random    $none tsort random_graph.txt
run tsort_missing   $none tsort missing.txt
run tsort_space_name $none tsort 'no such.txt'
run tsort_folder    $none tsort folder
run tsort_locked    $none tsort locked.txt
run tsort_extra     $none tsort chain.txt loop.txt
run tsort_extra_dashdash $none tsort -- chain.txt -x
run tsort_bad_option $none tsort -x chain.txt
run tsort_option_after $none tsort chain.txt -yz
run tsort_bad_long  $none tsort --bogus
run tsort_long_value $none tsort --help=x
run tsort_short_value $none tsort --v=1
limit tsort_long_token 'static memory limit' /dev/zero tsort
limit tsort_items   'static memory limit' many_tokens.txt tsort
limit tsort_pairs   'static memory limit' many_pairs.txt tsort
# (end of tsort)

# fmt
printf '%s\n' \
    'The quick brown fox jumps over the lazy dog.  It was a sunny day, and everyone' \
    'was happy (very happy) to be outside.  Really?  Yes!  "Quoted sentence."  And' \
    '(a parenthesized one.)  Then e.g. an abbreviation, i.e. not an end. One space after a' \
    'period.  Mr. Smith went to Washington; he said: "hello"!' \
    'Short.' \
    'Line.' \
    '' \
    'Second paragraph: words, more words, and still more words to fill the lines well past the' \
    'width, so that the filling has to choose its breaks between them all [with brackets],' \
    "'single quotes' and \`backquotes', (nested (parentheses).) and a last word" > prose.txt
printf '%s\n' \
    '   Indented paragraph with three spaces, which goes on and on for long enough to need' \
    '   breaking into a few lines when it is filled at a narrow width.' \
    'Unindented line, which starts a new paragraph that also goes on long enough to wrap.' \
    '' \
    '  First line of a crown paragraph, longer than the others are going to be at all,' \
    '    the second line indented more, and the' \
    '    third line too, all part of one paragraph in crown mode.' \
    'Tagged: a first line not indented' \
    '        but the rest are, in a tagged paragraph that runs on for a while to wrap.' \
    '        And a third line.' \
    "$(printf '\tTab-indented line with words\tand a tab inside it, long enough to be wrapped.')" \
    "$(printf '\tSecond tab line.')" \
    '   ' \
    "$(printf ' \t ')" \
    '' \
    '' \
    'One more paragraph,' \
    '   with a second line indented, so it starts a new paragraph.' \
    'One-line paragraph.' \
    '' \
    '      Lone indented line.' > indented.txt
printf '%s\n' \
    'short words then averyveryveryverylongwordthatisdefinitelylongerthanthewidthofanyline and' \
    'more words after it, then http://example.com/a/very/long/url/that/goes/on/and/on/forever.html' \
    'done. x y z averyveryveryverylongwordthatisdefinitelylongerthanthewidthofanylineagain.' > long_words.txt
printf '%s\n' \
    '# This is a comment block that goes on for quite a while, longer than the' \
    '# width allows, so it must be refilled with the prefix put back on each line.' \
    '#' \
    '#   An indented comment inside the block, which is long enough to be wrapped too.' \
    'code_line(that, is, not, a, comment);' \
    '    # an indented comment, after code, which also runs long enough to wrap around' \
    '    # and goes on here.' \
    '##double hash line, which may or may not match the prefix, long enough to wrap here' \
    '#no space after the hash but still a prefix line that is long enough to need wrapping' \
    ' #' \
    '  # x' > prefixed.txt
printf 'last paragraph with no newline at the end, long enough to wrap at forty columns.  ' > no_newline.txt
printf 'ends.\n  \t ' > blank_end.txt
printf 'one\n\n\n   \n\ntwo\n' > blank_lines.txt
printf 'a\r\nb\rc d\v e\f f\r\n\r\n  g\r\n' > crlf.txt
awk 'BEGIN { for (i = 0; i < 600; i++) printf "word%05d ", i; print "" }' > many_chars.txt
awk 'BEGIN { for (i = 0; i < 2200; i++) printf "w%d ", i; print "" }' > many_words.txt
awk 'BEGIN { for (i = 0; i < 997; i++) printf "w "; print "end." }' > words_997.txt
awk 'BEGIN { s = ""; for (i = 0; i < 4990; i++) s = s "y"; print "a b c " s " d e" }' > fill_text.txt
awk 'BEGIN { s = ""; for (i = 0; i < 50000; i++) s = s " "; print s "far word and more words"; print s "next line words" }' > deep_indent.txt
awk 'BEGIN { s = ""; for (i = 0; i < 1000001; i++) s = s " "; print s "x" }' > wide_indent.txt
awk 'BEGIN {
    srand(5)
    for (l = 0; l < 3000; l++) {
        if (rand() < 0.08) { print ""; continue }
        line = ""
        if (rand() < 0.2) { ind = int(rand() * 6); for (j = 0; j < ind; j++) line = line " " }
        if (rand() < 0.04) line = "\t" line
        n = 1 + int(rand() * 14)
        for (i = 0; i < n; i++) {
            len = 1 + int(rand() * 12); w = ""
            for (j = 0; j < len; j++) w = w sprintf("%c", 97 + int(rand() * 26))
            p = rand()
            if (p < 0.08) w = w "."; else if (p < 0.11) w = w "?"; else if (p < 0.16) w = w ","
            else if (p < 0.18) w = "(" w; else if (p < 0.2) w = w ".)"; else if (p < 0.21) w = w ";"
            sp = " "; q = rand(); if (q < 0.15) sp = "  "; else if (q < 0.18) sp = "\t"
            line = line w; if (i < n - 1) line = line sp
        }
        if (rand() < 0.1) line = line "  "
        print line
    }
}' > random_text.txt
run fmt_prose       $none fmt prose.txt
run fmt_stdin       prose.txt fmt
run fmt_dash        prose.txt fmt a.txt - indented.txt
run fmt_files       $none fmt prose.txt partial.txt indented.txt a.txt
run fmt_indented    $none fmt -w 40 indented.txt
run fmt_long_words  $none fmt -w 30 long_words.txt
run fmt_no_newline  $none fmt -w 40 no_newline.txt
run fmt_partial     $none fmt partial.txt
run fmt_blank_end   $none fmt blank_end.txt
run fmt_blank_lines $none fmt blank_lines.txt
run fmt_crlf        $none fmt crlf.txt
run fmt_bytes       $none fmt bytes.bin
run fmt_spaces      $none fmt spaces.txt
run fmt_empty       $none fmt empty.txt
run fmt_empty_stdin $none fmt
run fmt_big         $none fmt big.txt
run fmt_big_narrow  $none fmt -w 20 big.txt
run fmt_big_wide    $none fmt -w 2500 big.txt
run fmt_long_line   $none fmt long_line.txt a.txt
run fmt_many_chars  $none fmt many_chars.txt
run fmt_many_words  $none fmt -w 60 many_words.txt
run fmt_997_words   $none fmt -w 2500 words_997.txt
run fmt_fill_text   $none fmt fill_text.txt
run fmt_deep_indent $none fmt deep_indent.txt
run fmt_random      $none fmt random_text.txt
run fmt_random_40   $none fmt -w 40 random_text.txt
run fmt_random_goal $none fmt -w 100 -g 90 random_text.txt
run fmt_random_u    $none fmt -u -w 50 random_text.txt
run fmt_random_c    $none fmt -c -w 45 random_text.txt
run fmt_random_t    $none fmt -t -w 45 random_text.txt
run fmt_random_s    $none fmt -s -w 30 random_text.txt
run fmt_random_p    $none fmt -p '(' -w 35 random_text.txt
run fmt_width_w     $none fmt -w 40 prose.txt
run fmt_width_attached $none fmt -w40 prose.txt
run fmt_width_long  $none fmt --width=40 prose.txt
run fmt_width_long_apart $none fmt --width 40 prose.txt
run fmt_width_short_long $none fmt --w=50 prose.txt
run fmt_width_old   $none fmt -40 prose.txt
run fmt_width_old_then_w $none fmt -40 -w 30 prose.txt
run fmt_width_old_options $none fmt -60 -u -s prose.txt
run fmt_width_zero  $none fmt -w 0 prose.txt
run fmt_width_one   $none fmt -w 1 prose.txt
run fmt_width_most  $none fmt -w 2500 prose.txt
run fmt_width_blank $none fmt -w ' +30' prose.txt
run fmt_goal        $none fmt -g 50 prose.txt
run fmt_goal_width  $none fmt -g 50 -w 60 prose.txt
run fmt_goal_long   $none fmt --goal=30 prose.txt
run fmt_goal_zero   $none fmt -g 0 prose.txt
run fmt_goal_old    $none fmt -40 -g 20 prose.txt
run fmt_uniform     $none fmt -u prose.txt
run fmt_uniform_long $none fmt --uniform-spacing -w 50 indented.txt
run fmt_split       $none fmt -s -w 30 prose.txt
run fmt_split_long  $none fmt --split-only -w 40 indented.txt
run fmt_crown       $none fmt -c -w 40 indented.txt
run fmt_crown_long  $none fmt --crown-margin -w 50 indented.txt
run fmt_crown_big   $none fmt -c -w 30 big.txt
run fmt_tagged      $none fmt -t -w 40 indented.txt
run fmt_tagged_long $none fmt --tagged-paragraph -w 50 prose.txt
run fmt_tagged_big  $none fmt -t big.txt
run fmt_letters     $none fmt -cuw 35 indented.txt
run fmt_prefix      $none fmt -p '#' -w 40 prefixed.txt
run fmt_prefix_space $none fmt -p '# ' -w 40 prefixed.txt
run fmt_prefix_lead $none fmt -p '    #' -w 40 prefixed.txt
run fmt_prefix_long $none fmt --prefix=## -w 30 prefixed.txt
run fmt_prefix_attached $none fmt -p# -c -w 35 prefixed.txt
run fmt_prefix_none $none fmt -p zz -w 30 prefixed.txt
run fmt_prefix_blank $none fmt -p '  ' -w 30 indented.txt
run fmt_prefix_tabs $none fmt -p Tab -w 30 indented.txt
run fmt_option_after $none fmt prose.txt -w 30
run fmt_dashdash    $none fmt -w 50 -- prose.txt
run fmt_missing     $none fmt a.txt missing.txt a.txt
run fmt_space_name  $none fmt 'no such.txt'
run fmt_folder      $none fmt folder a.txt
run fmt_locked      $none fmt locked.txt
run fmt_dash_file   $none fmt -- -w
run fmt_bad_width   $none fmt -w abc a.txt
run fmt_negative_width $none fmt -w -5 a.txt
run fmt_empty_width $none fmt -w '' a.txt
run fmt_width_suffix $none fmt -w '12 ' a.txt
run fmt_width_range $none fmt -w 2501 a.txt
run fmt_width_large $none fmt -w 1073741824 a.txt
run fmt_width_half  $none fmt -w 1073741823 a.txt
run fmt_width_huge  $none fmt -w 99999999999999999999 a.txt
run fmt_width_old_bad $none fmt -72x a.txt
run fmt_width_old_huge $none fmt -1000000000000 a.txt
run fmt_goal_over   $none fmt -g 80 a.txt
run fmt_goal_over_width $none fmt -w 70 -g 71 a.txt
run fmt_goal_bad    $none fmt -g x -w 50 a.txt
run fmt_width_first $none fmt -g x -w 3000 a.txt
run fmt_digit_later $none fmt -s -7 a.txt
run fmt_digit_cluster $none fmt -s7 a.txt
run fmt_bad_option  $none fmt -x a.txt
run fmt_bad_long    $none fmt --bogus a.txt
run fmt_no_width    $none fmt -w
run fmt_no_goal     $none fmt -g
run fmt_no_prefix   $none fmt -p
run fmt_long_no_value $none fmt --width
run fmt_long_short_no_value $none fmt --p
run fmt_long_value  $none fmt --crown=1 a.txt
run fmt_help_value  $none fmt --help=x
run fmt_error_order $none fmt -w abc -x a.txt
limit fmt_wide      'wider than 1000000 columns' wide_indent.txt fmt
limit fmt_too_many  'the limit is 1024' $none fmt $(for i in $(seq 1025); do printf 'a.txt '; done)
# (end of fmt)

# expr, test, [
run expr_add        $none expr 1 + 2
run expr_precedence $none expr 1 + 2 '*' 3
run expr_precedence_compare $none expr 1 + 1 = 2
run expr_left_to_right $none expr 10 - 4 - 3
run expr_left_to_right_divide $none expr 100 / 10 / 5
run expr_parentheses $none expr '(' 1 + 2 ')' '*' 3
run expr_nested     $none expr '(' '(' 2 + 3 ')' '*' '(' 4 - 1 ')' ')' / 2
run expr_parenthesized_string $none expr '(' hello ')'
run expr_divide     $none expr 17 / 5
run expr_divide_negative $none expr -17 / 5
run expr_divide_both_negative $none expr -17 / -5
run expr_remainder  $none expr 17 % 5
run expr_remainder_negative $none expr -17 % 5
run expr_remainder_negative_divisor $none expr 17 % -5
run expr_multiply_chain $none expr 2 '*' 3 '*' 7 / 4 % 4
run expr_subtract_negative $none expr 3 - -4
run expr_zero_result $none expr 3 - 3
run expr_leading_zeros $none expr 007 + 0010
run expr_leading_zeros_alone $none expr 007
run expr_negative_zero $none expr -0
run expr_negative_zero_sum $none expr -0 + 0
run expr_negative   $none expr -5
run expr_large      $none expr 999999999999999999 - 1
run expr_large_negative $none expr -999999999999999999 + 999999999999999998
run expr_large_product $none expr 999999999 '*' -999999999
run expr_large_zeros $none expr 000000000000000000000000000001 + 1
run expr_less       $none expr 10 '<' 9
run expr_less_strings $none expr 10 '<' 9a
run expr_less_equal $none expr 9 '<=' 9
run expr_equal      $none expr abc = abc
run expr_equal_twice $none expr abc == abd
run expr_not_equal  $none expr abc '!=' abd
run expr_greater_equal $none expr b '>=' c
run expr_greater    $none expr -3 '>' -10
run expr_greater_strings $none expr -3 '>' -10x
run expr_compare_zeros $none expr 0010 = 10
run expr_compare_negative_zero $none expr -0 = 0
run expr_compare_long $none expr 99999999999999999999 '>' 99999999999999999998
run expr_compare_long_negative $none expr -99999999999999999999 '<' -99999999999999999998
run expr_compare_empty $none expr '' '<' a
run expr_compare_bytes $none expr $'\xff' '>' a
run expr_compare_prefix $none expr ab '<' abc
run expr_compare_chain $none expr 3 '<' 2 '<' 1
run expr_compare_sum $none expr '(' 3 '>' 2 ')' + 1
run expr_or         $none expr 0 '|' 5
run expr_or_left    $none expr a '|' b
run expr_or_empty   $none expr '' '|' ''
run expr_or_zeros   $none expr 00 '|' -0
run expr_or_chain   $none expr '' '|' 0 '|' x
run expr_and        $none expr 3 '&' 4
run expr_and_empty  $none expr 3 '&' ''
run expr_and_zero_left $none expr 0 '&' 4
run expr_and_strings $none expr a '&' b
run expr_or_and     $none expr 0 '|' 2 '&' 3
run expr_and_compare $none expr 1 '<' 2 '&' 3 '>' 4
run expr_skip_or    $none expr 1 '|' 1 / 0
run expr_skip_and   $none expr 0 '&' 1 / 0
run expr_skip_non_integer $none expr 1 '|' a + 1
run expr_skip_nested $none expr 0 '&' '(' 1 / 0 '|' 2 ')'
run expr_skip_match $none expr 1 '|' a : b
run expr_skip_keyword_match $none expr '' '&' match a b
run expr_skip_compare $none expr '' '&' a '<' b
run expr_skip_then_evaluate $none expr 0 '&' 1 / 0 '|' 7
run expr_evaluated_or $none expr 0 '|' 1 / 0
run expr_length     $none expr length hello
run expr_length_empty $none expr length ''
run expr_length_sum $none expr length 1234 + 1
run expr_length_nested $none expr length length abcdefghijklm
run expr_length_parentheses $none expr length '(' 1 + 22 ')'
run expr_length_operator $none expr length '*'
run expr_length_binary $none expr length = length
run expr_substr     $none expr substr hello 2 3
run expr_substr_zero $none expr substr hello 0 2
run expr_substr_negative $none expr substr hello 2 -1
run expr_substr_past $none expr substr hello 6 1
run expr_substr_rest $none expr substr hello 4 99
run expr_substr_huge $none expr substr hello 2 99999999999999999999999
run expr_substr_huge_start $none expr substr hello 99999999999999999999999 1
run expr_substr_negative_zero $none expr substr hello -0 2
run expr_substr_not_number $none expr substr hello a 2
run expr_substr_number $none expr substr '(' 100 + 2345 ')' 2 2
run expr_substr_quote $none expr substr abc 1 + 1
run expr_index      $none expr index abcd dc
run expr_index_none $none expr index abcd xyz
run expr_index_empty $none expr index abcd ''
run expr_index_number $none expr index 12345 54 + 1
run expr_quote      $none expr + length
run expr_quote_operator $none expr + '*'
run expr_quote_parenthesis $none expr + '('
run expr_quote_sum  $none expr 1 + + 2
run expr_operator_alone $none expr '*'
run expr_minus_alone $none expr -
run expr_equal_alone $none expr =
run expr_bar_alone  $none expr '|'
run expr_empty      $none expr ''
run expr_bytes      $none expr $'caf\xc3\xa9 \x01'
run expr_dashdash   $none expr -- 5 + 1
run expr_dashdash_only $none expr --
run expr_dashdash_twice $none expr -- --
run expr_dashdash_help $none expr -- --help
run expr_option_like $none expr -x
run expr_help_value $none expr --help=x
run expr_unknown_long $none expr --x
run expr_missing    $none expr
run expr_missing_after $none expr 1 +
run expr_missing_after_quote $none expr +
run expr_missing_keyword $none expr length
run expr_missing_substr $none expr substr abc 1
run expr_missing_operand $none expr '('
run expr_expecting_after $none expr '(' 1
run expr_expecting_instead $none expr '(' 1 2
run expr_expecting_nested $none expr '(' '(' 1 ')'
run expr_unexpected_parenthesis $none expr ')'
run expr_unexpected_parenthesis_after $none expr 1 + ')'
run expr_empty_parentheses $none expr '(' ')'
run expr_unexpected  $none expr 1 2
run expr_unexpected_after_parentheses $none expr '(' 1 ')' 2
run expr_unexpected_quote $none expr a "b'c"
run expr_unexpected_escapes $none expr a $'b\tc\\d\n\x7f\xff"'
run expr_unexpected_empty $none expr a ''
run expr_non_integer $none expr a + 1
run expr_non_integer_right $none expr 1 '*' x
run expr_non_integer_plus $none expr +3 + 1
run expr_non_integer_space $none expr ' 1' + 1
run expr_non_integer_empty $none expr '' - 1
run expr_division_by_zero $none expr 1 / 0
run expr_remainder_by_zero $none expr 1 % 00
run expr_division_by_negative_zero $none expr 5 / -0
run expr_non_integer_first $none expr a / 0
run expr_error_order $none expr 1 / 0 + ')'
run expr_syntax_first $none expr 1 + ')' / 0
limit_status=3 limit expr_large_operand 'the numbers this expr takes' $none expr 99999999999999999999 + 1
limit_status=3 limit expr_large_sum 'the numbers this expr takes' $none expr 999999999999999999 + 1
limit_status=3 limit expr_large_difference 'the numbers this expr takes' $none expr -999999999999999999 - 1
limit_status=3 limit expr_large_product 'the numbers this expr takes' $none expr 1000000000 '*' 1000000000
limit_status=3 limit expr_deep 'nests more than 16384 deep' $none expr $(printf '( %.0s' $(seq 16385)) 1
run expr_many_parentheses $none expr $(printf '( %.0s' $(seq 1000)) 7 $(printf ') %.0s' $(seq 1000)) + 1
run expr_match_length $none expr abc : 'a.'
run expr_match_group $none expr abc : 'a\(b\)c'
run expr_match_anchored $none expr abc : 'b'
run expr_match_star_empty $none expr abc : 'x*'
run expr_match_group_none $none expr abc : '\(x\)*'
run expr_match_group_unmatched $none expr abc : '\(b\)'
run expr_match_caret $none expr abc : '^ab'
run expr_match_dollar $none expr abc : 'abc$'
run expr_match_dollar_short $none expr abc : 'ab$'
run expr_match_longest $none expr aaa : 'a*'
run expr_match_keyword $none expr match abc 'a\(.\)'
run expr_match_class $none expr aXc : 'a[[:upper:]]c'
run expr_match_bracket $none expr 'a]c' : 'a[]]c'
run expr_match_negated $none expr abc : '[^b]*'
run expr_match_interval $none expr aaaa : 'a\{2,3\}'
run expr_match_interval_open $none expr aaaa : 'a\{1,\}'
run expr_match_interval_zero $none expr abc : 'a\{0\}'
run expr_match_star_first $none expr '*a' : '*a'
run expr_match_star_group $none expr '*a' : '\(*a\)'
run expr_match_backreference $none expr abab : '\(ab\)\1'
run expr_match_backreference_none $none expr abac : '\(ab\)\1'
run expr_match_backreference_length $none expr xx : '\(.\)\1'
run expr_match_two_groups $none expr ab : '\(a\)\(b\)'
run expr_match_nested_groups $none expr abc : '\(a\(b\)\)c'
run expr_match_repeated_group $none expr ababc : '\(ab\)*'
run expr_match_zero_group $none expr 0 : '\(0\)'
run expr_match_zero_length $none expr 0 : '0*'
run expr_match_empty $none expr '' : ''
run expr_match_empty_pattern $none expr abc : ''
run expr_match_empty_group $none expr abc : '\(\)'
run expr_match_number $none expr 12345 : '[0-9]*' + 1
run expr_match_then_compare $none expr abc : 'a\(.*\)' = bc
run expr_match_precedence $none expr 2 '*' 12 : '1.'
run expr_match_chain $none expr abc : 'a\(..\)' : 'b\(.\)'
run expr_match_parentheses $none expr '(' abc ')' : 'a\(b\)'
run expr_match_newline $none expr $'a\nb' : 'a.b'
run expr_match_bytes $none expr $'\xffab' : '.\(a\)'
run expr_match_negated_byte $none expr $'\xff' : '[^a]'
run expr_match_escaped_dot $none expr a.c : 'a\.c'
run expr_match_escaped_star $none expr 'a*' : 'a\*'
run expr_match_equivalence $none expr abc : '[[=a=]]'
run expr_match_collating $none expr abc : '[[.a.]]'
run expr_match_range $none expr cab : '[a-c]*'
run expr_match_pathological $none expr "$(printf 'a%.0s' $(seq 5000))" : '\(a*\)*b'
run expr_match_long $none expr "$(printf 'ab%.0s' $(seq 20000))" : '\(ab\)*'
run expr_match_unmatched_bracket $none expr abc : '[a'
run expr_match_unmatched_class $none expr abc : '[[:alpha:]'
run expr_match_empty_bracket $none expr abc : '[]'
run expr_match_unmatched_group $none expr abc : '\('
run expr_match_unopened_group $none expr abc : '\)'
run expr_match_unmatched_brace $none expr abc : 'a\{1'
run expr_match_unmatched_brace_letter $none expr abc : 'a\{1,x'
run expr_match_unmatched_brace_group $none expr abc : '\(a\{1,x\)'
run expr_match_bad_interval $none expr abc : 'a\{2,1\}'
run expr_match_bad_interval_letter $none expr abc : 'a\{x\}'
run expr_match_bad_interval_empty $none expr abc : 'a\{\}'
run expr_match_bad_interval_first $none expr abc : 'a\{1,0\}x\{'
run expr_match_too_big $none expr abc : 'a\{1,32768\}'
run expr_match_trailing_backslash $none expr abc : 'a\'
run expr_match_bad_backreference $none expr abc : '\(a\)\2'
run expr_match_bad_class $none expr abc : '[[:foo:]]'
run expr_match_bad_collating $none expr abc : '[[.foo.]]'
run expr_match_bad_range $none expr abc : '[a-c-e]'
run expr_match_bad_range_class $none expr abc : '[a-[:alpha:]]'
run expr_match_skipped $none expr 1 '|' abc : '\('
run expr_match_missing $none expr abc :
run expr_match_keyword_missing $none expr match abc
limit_status=3 limit expr_match_extension 'this expr refuses' $none expr abc : 'a\+'
limit_status=3 limit expr_match_word 'this expr refuses' $none expr abc : '\w'
limit_status=3 limit expr_match_repeated_repetition 'this expr refuses' $none expr abc : 'a**'
limit_status=3 limit expr_match_brace_alone 'this expr refuses' $none expr 'a}' : 'a\}'
limit_status=3 limit expr_match_no_least 'this expr refuses' $none expr abc : 'a\{,2\}'
limit_status=3 limit expr_match_interval_large 'this expr refuses' $none expr abc : 'a\{256\}'
limit_status=3 limit expr_match_reversed_range 'this expr refuses' $none expr abc : '[z-a]'
limit_status=3 limit expr_match_groups 'more than 9 groups' $none expr a : '\(\(\(\(\(\(\(\(\(\(a\)\)\)\)\)\)\)\)\)\)'
limit_status=3 limit expr_match_high_byte '7-bit ASCII' $none expr abc : $'\xff'
limit_status=3 limit expr_match_budget 'more than 1048576 steps' $none expr "$(printf 'a%.0s' $(seq 25))" : '\(a*\)*\1b'
# grep
run grep_basic      $none grep e a.txt
run grep_none       $none grep zzz a.txt
run grep_stdin      a.txt grep o
run grep_dash       a.txt grep o -
run grep_dash_and_file a.txt grep o a.txt -
run grep_two_files  $none grep o a.txt twelve.txt
run grep_n          $none grep -n e a.txt
run grep_n_files    $none grep -n '[aeiou]' a.txt twelve.txt
run grep_c          $none grep -c e a.txt twelve.txt
run grep_c_none     $none grep -c zzz a.txt
run grep_c_n        $none grep -n -c o a.txt
run grep_v          $none grep -v one a.txt
run grep_cv         $none grep -cv one a.txt
run grep_x          $none grep -x three a.txt
run grep_x_partial  $none grep -x thre a.txt
run grep_x_star     $none grep -x 't.*' a.txt
run grep_x_v        $none grep -xv three a.txt
run grep_E          $none grep -E 'o+|ee' a.txt
run grep_E_group    $none grep -E '(t[a-z])+e' a.txt
run grep_E_interval $none grep -E 'e{2}' a.txt
run grep_G          $none grep -G 'e\{2\}' a.txt
run grep_F          $none grep -F 'o.' a.txt
run grep_F_dot      $none grep -F 'e t' a.txt
run grep_F_special  $none grep -F '[a]*.^$\' a.txt
run grep_F_x        $none grep -Fx three a.txt
run grep_e_twice    $none grep -e one -e three a.txt
run grep_e_file_first $none grep -e one a.txt twelve.txt
run grep_newline    $none grep $'one\nthree' a.txt
run grep_empty      $none grep '' a.txt
run grep_empty_v    $none grep -v '' a.txt
run grep_empty_or   $none grep -e '' -e x a.txt
run grep_l          $none grep -l o a.txt twelve.txt
run grep_l_twice    $none grep -l e a.txt a.txt
run grep_L          $none grep -L o a.txt twelve.txt
run grep_l_c        $none grep -lc o a.txt
run grep_l_v        $none grep -lv o a.txt
run grep_q          $none grep -q o a.txt
run grep_q_none     $none grep -q zzz a.txt
run grep_q_missing  $none grep -q o a.txt nofile
run grep_q_l        $none grep -ql o a.txt
run grep_missing    $none grep o a.txt nofile
run grep_missing_only $none grep o nofile
run grep_s          $none grep -s o nofile a.txt
run grep_folder     $none grep o folder
run grep_locked     $none grep o locked.txt
run grep_h          $none grep -h o a.txt a.txt
run grep_H          $none grep -H o a.txt
run grep_H_stdin    a.txt grep -H o
run grep_H_c        $none grep -Hc o a.txt
run grep_space_name $none grep o 'with space.txt' a.txt
run grep_partial    $none grep end partial.txt
run grep_partial_v  $none grep -v zzz partial.txt
run grep_empty_file $none grep -c x empty.txt
run grep_big        $none grep -c '9$' big.txt
run grep_big_n      $none grep -n 'line 2999[0-9] ' big.txt
run grep_big_v      $none grep -vc 'line' big.txt
run grep_spaces     $none grep -n '[[:space:]]$' spaces.txt
run grep_tab        $none grep -c $'\t' spaces.txt
run grep_binary     $none grep y bytes.bin
run grep_binary_count $none grep -c y bytes.bin
run grep_binary_none $none grep zzz bytes.bin
run grep_binary_lines $none grep -c '' bytes.bin
run grep_binary_lines_v $none grep -vc 'x' bytes.bin
run grep_binary_after_text $none grep -c '' bytes.bin a.txt
run grep_binary_negated $none grep -c '[^a-z]' bytes.bin
run grep_backreference $none grep '\(e\)\1' a.txt
run grep_backreference_E $none grep -E '(o).*\1' a.txt
run grep_backreference_x $none grep -x '\(.*\)\1' twelve.txt
run grep_anchors    $none grep '^t.*e$' a.txt
run grep_star_first $none grep -c '*' a.txt
run grep_digits     $none grep -c '[[:digit:]]\{5\}' big.txt
run grep_longest    $none grep -E 'a|ab' twelve.txt
run grep_pathological $none grep -cE '(i*)*q' big.txt
run grep_unmatched  $none grep '\(' a.txt
run grep_unmatched_bracket $none grep -E '[a' a.txt
run grep_unmatched_brace $none grep 'a\{1' a.txt
run grep_bad_interval $none grep -E 'x{2,1}' a.txt
run grep_bad_class  $none grep '[[:foo:]]' a.txt
run grep_bad_range  $none grep '[z-a]' a.txt
run grep_bad_backreference $none grep '\(a\)\2' a.txt
run grep_trailing_backslash $none grep 'a\' a.txt
run grep_i          $none grep -i apple cases.txt
run grep_i_letter   $none grep -i 'A' cases.txt
run grep_i_range    $none grep -i '[a-c]h' cases.txt
run grep_i_class    $none grep -i '[[:upper:]]an' cases.txt
run grep_i_negated  $none grep -i '[^a-z]' cases.txt
run grep_i_negated_class $none grep -i '[^[:lower:]]' cases.txt
run grep_i_E        $none grep -iE 'b(an)+a' cases.txt
run grep_i_F        $none grep -iF 'cherry' cases.txt
run grep_i_equivalence $none grep -i '[[=a=]]pple' cases.txt
run grep_y          $none grep -y apple cases.txt
run grep_i_mixed_range $none grep -i '[A-z]' cases.txt
run grep_i_count    $none grep -ic 'z' cases.txt
run grep_i_v        $none grep -iv 'a' cases.txt
run grep_i_x        $none grep -ix 'z-Z' cases.txt
run grep_i_long     $none grep --ignore-case APPLE cases.txt
run grep_i_last     $none grep -i --no-ignore-case APPLE cases.txt
run grep_i_last_i   $none grep --no-ignore-case -i APPLE cases.txt
run grep_i_backreference $none grep -i '\(z\)-\1' cases.txt
run grep_o_i_backreference $none grep -oi '\(Z\)-\1' cases.txt
run grep_m          $none grep -m1 e a.txt
run grep_m_zero     $none grep -m 0 e a.txt
run grep_m_zero_missing $none grep -m 0 e nofile
run grep_m_count    $none grep -m1 -c e a.txt
run grep_m_v        $none grep -m2 -v x twelve.txt
run grep_m_files    $none grep -m1 -c '' twelve.txt a.txt
run grep_m_negative $none grep -m -1 e a.txt
limit_status=2 limit grep_m_invalid 'invalid max count' $none grep -m x e a.txt
run grep_m_long     $none grep --max-count=1 e a.txt
run grep_m_l        $none grep -m1 -l e a.txt
run grep_o_n                $none grep -on 'fo*' words.txt
run grep_w                  $none grep -w foo words.txt
run grep_o_w                $none grep -ow foo words.txt
run grep_o_empty_matches    $none grep -o 'x*' words.txt
run grep_o_w_shorter        $none grep -ow 'foo.*' words.txt
run grep_o_c                $none grep -c -o foo words.txt
run grep_o_v                $none grep -ov foo words.txt
run grep_o_x                $none grep -ox 'foo.bar.foobar' words.txt
run grep_o_patterns         $none grep -o -e foo -e foob -e bar words.txt
run grep_o_E                $none grep -oE '(foo|bar)+' words.txt
run grep_o_w_any            $none grep -ow '[a-z]*' words.txt
run grep_o_i                $none grep -oi FOO words.txt
run grep_w_empty            $none grep -w 'x*' words.txt
run grep_w_empty_n          $none grep -wn 'x*' words.txt
run grep_w_c                $none grep -wc 'b.*' words.txt
run grep_w_patterns         $none grep -w -e foob -e bar words.txt
run grep_o_w_prefix         $none grep -ow 'f[a-z]*' words.txt
run grep_w_E_alternatives   $none grep -wE 'foo|foobar' words.txt
run grep_o_w_E_alternatives $none grep -owE 'foo|foobar' words.txt
run grep_w_x                $none grep -wx foo words.txt
run grep_o_H_anchor         $none grep -oH '^f' words.txt
run grep_o_anchor_once      $none grep -o '^.' words.txt
run grep_o_end              $none grep -o '.$' words.txt
run grep_o_w_star           $none grep -ow 'o*' words.txt
run grep_w_F                $none grep -wF foo words.txt
run grep_o_w_F              $none grep -owF -e foo -e bar words.txt
run grep_o_backreference    $none grep -o '\(o\)\1' words.txt
run grep_o_w_backreference  $none grep -ow '\(o\)\1' words.txt
run grep_w_backreference    $none grep -w '\(fo\)o' words.txt
run grep_o_m                $none grep -om1 o words.txt
run grep_w_cut_dollar       $none grep -wE 'abc$|abc-' words.txt
run grep_o_w_cut_dollar     $none grep -owE 'abc$|abc-|def$' words.txt
run grep_conflict   $none grep -E -F o a.txt
run grep_conflict_G $none grep -G -E o a.txt
run grep_no_args    $none grep
limit_status=2 limit grep_e_missing 'requires an argument' $none grep -e
limit_status=2 limit grep_bad_option 'invalid option' $none grep -Q x a.txt
limit_status=2 limit grep_bad_long 'unrecognized option' $none grep --foo x a.txt
limit_status=2 limit grep_recursive 'option -r is not supported yet' $none grep -r x .
limit_status=2 limit grep_context "option '--context' is not supported yet" $none grep --context=2 x a.txt
limit_status=2 limit grep_long_line 'longer than 65536 bytes' $none grep -c x long_line.txt
limit_status=2 limit grep_extension 'this grep refuses' $none grep 'o\+' a.txt
limit_status=2 limit grep_extended_brace 'this grep refuses' $none grep -E 'a{1' a.txt
limit_status=2 limit grep_patterns 'more than 8 patterns' $none grep $'a\nb\nc\nd\ne\nf\ng\nh\ni' a.txt
limit_status=2 limit grep_high_byte '7-bit ASCII' $none grep $'\xff' bytes.bin
run sed_p             $none sed p five.txt
run sed_n_p           $none sed -n p five.txt
run sed_range         $none sed -n '2,4p' five.txt
run sed_range_regex   $none sed '2,/4/d' five.txt
run sed_range_regexes $none sed '/2/,/[24]/d' five.txt
run sed_range_back    $none sed '4,2d' five.txt
run sed_range_zero    $none sed -n '0,/2/p' five.txt
run sed_range_zero_first $none sed '0,/1/d' five.txt
run sed_range_one     $none sed '1,/1/d' five.txt
run sed_q             $none sed 2q five.txt
run sed_q_later       $none sed '2q;s/^/x/' five.txt
run sed_equals        $none sed = five.txt
run sed_last_number   $none sed -n '$=' five.txt
run sed_N             $none sed '$!N;s/\n/+/' five.txt
run sed_N_p           $none sed -n '$!N;s/\n/+/p' five.txt
run sed_N_last        $none sed N five.txt
run sed_N_twice       $none sed 'N;N;s/\n/,/g' five.txt
run sed_s             $none sed 's/o/0/' edit.txt
run sed_s_g           $none sed 's/o/0/g' edit.txt
run sed_s_nth         $none sed 's/o/0/2' edit.txt
run sed_s_nth_g       $none sed 's/o/0/2g' edit.txt
run sed_s_empty_g     $none sed 's/a*/x/g' edit.txt
run sed_s_empty_all   $none sed 's/x*/-/g' edit.txt
run sed_s_empty_nth   $none sed 's/b*/-/2' edit.txt
run sed_s_p           $none sed -n 's/foo/F/p' edit.txt
run sed_s_groups      $none sed 's/\(o\)\(.\)/\2\1/g' edit.txt
run sed_s_E           $none sed -E 's/(l+)(o)/[\2\1]/' edit.txt
run sed_s_whole       $none sed 's/o/&&/g' edit.txt
run sed_s_ampersand   $none sed 's/o/\&/' edit.txt
run sed_s_newline     $none sed 's/l/\n/' edit.txt
run sed_s_delimiter   $none sed 's|o|/|g' edit.txt
run sed_s_last_regex  $none sed '/foo/s//F/g' edit.txt
run sed_s_I           $none sed 's/HELLO/hi/I' edit.txt
run sed_s_backreference_I $none sed -n 's/\(o\) \1/[&]/Ip' edit.txt
run sed_empty_lines   $none sed '/^$/d' edit.txt
run sed_two_commands  $none sed '1d;3d' edit.txt
run sed_e             $none sed -e 's/a/A/' -e 's/b/B/' edit.txt
run sed_not_line      $none sed '2!d' edit.txt
run sed_not_regex     $none sed '/o/!d' edit.txt
run sed_address_delimiter $none sed -n '\,o b,p' edit.txt
run sed_address_I     $none sed -n '/HELLO/Ip' edit.txt
run sed_r             $none sed -r 's/(o+)/<\1>/g' edit.txt
run sed_range_regex_I $none sed '/FOO/I,$d' edit.txt
run sed_comment       $none sed -n '# all
p' a.txt
run sed_partial_p     $none sed p partial.txt
run sed_partial_n_p   $none sed -n p partial.txt
run sed_partial_s     $none sed 's/n/N/' partial.txt
run sed_partial_equals $none sed = partial.txt
run sed_partial_files $none sed p partial.txt a.txt
run sed_stdin         five.txt sed 's/3/x/'
run sed_dash          five.txt sed -n '$p' a.txt - a.txt
run sed_missing       $none sed p nofile a.txt
run sed_locked        $none sed p locked.txt
run sed_unknown       $none sed k a.txt
run sed_unterminated  $none sed 's/b/x' a.txt
run sed_s_flag        $none sed 's/b/x/q' a.txt
run sed_extra         $none sed 'p x' a.txt
run sed_reference     $none sed 's/b/\1/' a.txt
run sed_reference_end $none sed 's/\(b\)/\2/2p' a.txt
run sed_line_zero     $none sed 0p a.txt
run sed_line_zero_range $none sed '0,3p' a.txt
run sed_q_range       $none sed '1,2q' a.txt
run sed_g_twice       $none sed 's/a/b/gg' a.txt
run sed_nth_zero      $none sed 's/a/b/0' a.txt
run sed_address_open  $none sed '/abc' a.txt
run sed_comma         $none sed '1,' a.txt
run sed_not_twice     $none sed '1!!p' a.txt
run sed_no_command    $none sed '1' a.txt
run sed_bad_regex     $none sed 's/\(a/x/' a.txt
limit sed_no_args 'a script is needed' $none sed
limit sed_bad_option 'invalid option' $none sed -Q p a.txt
limit sed_in_place 'option -i is not supported yet' $none sed -i p a.txt
limit sed_file "option '--file' is not supported yet" $none sed --file=x.sed a.txt
limit sed_block "the command '{'" $none sed -n '/b/{p}' a.txt
limit sed_y "the command 'y'" $none sed 'y/abc/xyz/' a.txt
limit sed_w_flag "the \`s' flag 'w'" $none sed 's/a/b/w out' a.txt
limit sed_extension 'this sed refuses' $none sed 's/o\+/x/' a.txt
limit sed_long_line 'longer than 65536 bytes' $none sed p long_line.txt
limit sed_patterns 'more than 8 patterns' $none sed -n '/1/p;/2/p;/3/p;/4/p;/5/p;/6/p;/7/p;/8/p;/9/p' a.txt
limit sed_expressions 'more than 8 times' $none sed -e p -e p -e p -e p -e p -e p -e p -e p -e p a.txt
# csplit's cases run in a fresh folder, then show the files it left.
pieces='; s=$?; head -v -n 99 -- * 2>&1; exit $s'
scripted csplit_3 csplit '$t ../csplit_ten.txt 3'"$pieces"
scripted csplit_3_7 csplit '$t ../csplit_ten.txt 3 7'"$pieces"
scripted csplit_3_repeat_2 csplit '$t ../csplit_ten.txt 3 {2}'"$pieces"
scripted csplit_3_forever csplit '$t ../csplit_ten.txt 3 {*}'"$pieces"
scripted csplit_4_forever csplit '$t ../csplit_ten.txt 4 {*}'"$pieces"
scripted csplit_11 csplit '$t ../csplit_ten.txt 11'"$pieces"
scripted csplit_10 csplit '$t ../csplit_ten.txt 10'"$pieces"
scripted csplit_1 csplit '$t ../csplit_ten.txt 1'"$pieces"
scripted csplit_3_3 csplit '$t ../csplit_ten.txt 3 3'"$pieces"
scripted csplit_5_3 csplit '$t ../csplit_ten.txt 5 3'"$pieces"
scripted csplit_0 csplit '$t ../csplit_ten.txt 0'"$pieces"
scripted csplit_re_a_forever csplit '$t ../csplit_abc.txt /a/ {*}'"$pieces"
scripted csplit_re_a csplit '$t ../csplit_abc.txt /a/'"$pieces"
scripted csplit_re_a_re_a csplit '$t ../csplit_abc.txt /a/ /a/'"$pieces"
scripted csplit_re_a_1_forever csplit '$t ../csplit_abc.txt /a/1 {*}'"$pieces"
scripted csplit_re_a_minus_1_forever csplit '$t ../csplit_abc.txt /a/-1 {*}'"$pieces"
scripted csplit_skip_a_skip_re_c csplit '$t ../csplit_abc.txt %a% /c/'"$pieces"
scripted csplit_skip_b_skip_1 csplit '$t ../csplit_abc.txt %b%1'"$pieces"
scripted csplit_re_x csplit '$t ../csplit_abc.txt /x/'"$pieces"
scripted csplit_minus_k_re_x csplit '$t -k ../csplit_abc.txt /x/'"$pieces"
scripted csplit_re_a_repeat_5 csplit '$t ../csplit_abc.txt /a/ {5}'"$pieces"
scripted csplit_minus_k_re_a_repeat_5 csplit '$t -k ../csplit_abc.txt /a/ {5}'"$pieces"
scripted csplit_re_b_forever csplit '$t ../csplit_abc.txt /b/ {*}'"$pieces"
scripted csplit_minus_z_re_a_forever csplit '$t -z ../csplit_abc.txt /a/ {*}'"$pieces"
scripted csplit_minus_s_re_c csplit '$t -s ../csplit_abc.txt /c/'"$pieces"
scripted csplit_minus_f_pre_minus_n_3_re_c csplit '$t -f pre -n 3 ../csplit_abc.txt /c/'"$pieces"
scripted csplit_partial_re_y csplit '$t ../csplit_partial.txt /y/'"$pieces"
scripted csplit_re_5_plus_2_re_3 csplit '$t ../csplit_ten.txt /5/+2 /3/'"$pieces"
scripted csplit_5_re_3 csplit '$t ../csplit_ten.txt 5 /3/'"$pieces"
scripted csplit_re_5_minus_6 csplit '$t ../csplit_ten.txt /5/-6'"$pieces"
scripted csplit_re_a_repeat_0 csplit '$t ../csplit_abc.txt '\''/a/'\'' '\''{0}'\'''"$pieces"
scripted csplit_none csplit '$t ../csplit_abc.txt'"$pieces"
scripted csplit_x csplit '$t ../csplit_abc.txt '\''x'\'''"$pieces"
scripted csplit_re_a_2 csplit '$t ../csplit_abc.txt '\''/a'\'''"$pieces"
scripted csplit_re_a_x csplit '$t ../csplit_abc.txt '\''/a/x'\'''"$pieces"
scripted csplit_repeat_2 csplit '$t ../csplit_abc.txt '\''{2}'\'''"$pieces"
scripted csplit_nofile_1 csplit '$t nofile 1'"$pieces"
scripted csplit_0x2 csplit '$t ../csplit_ten.txt 0x2'"$pieces"
scripted csplit_2_repeat_3_9 csplit '$t ../csplit_ten.txt 2 {3} 9'"$pieces"
scripted csplit_re_paren csplit '$t ../csplit_abc.txt '\''/\(/'\'''"$pieces"
scripted csplit_re_a_repeat_x csplit '$t ../csplit_abc.txt '\''/a/'\'' '\''{x}'\'''"$pieces"
scripted csplit_re_a_repeat_2 csplit '$t ../csplit_abc.txt '\''/a/'\'' '\''{2'\'''"$pieces"
scripted csplit_re_a_repeat_minus_1 csplit '$t ../csplit_abc.txt '\''/a/'\'' '\''{-1}'\'''"$pieces"
scripted csplit_minus_n_x_re_c csplit '$t -n x ../csplit_abc.txt /c/'"$pieces"
scripted csplit_minus_n_1_re_a_forever csplit '$t -n 1 ../csplit_abc.txt /a/ {*}'"$pieces"
scripted csplit_minus_n_0_re_c csplit '$t -n 0 ../csplit_abc.txt /c/'"$pieces"
scripted csplit_re_a_plus csplit '$t ../csplit_abc.txt /a/+'"$pieces"
scripted csplit_re_a_plus_1x csplit '$t ../csplit_abc.txt /a/+1x'"$pieces"
scripted csplit_skip_a_skip_minus_1 csplit '$t ../csplit_abc.txt '\''%a%-1'\'''"$pieces"
scripted csplit_skip_c_skip_minus_1_re_a csplit '$t ../csplit_abc.txt '\''%c%-1'\'' /a/'"$pieces"
scripted csplit_empty_re_a csplit '$t ../empty.txt /a/'"$pieces"
scripted csplit_empty_1 csplit '$t ../empty.txt 1'"$pieces"
scripted csplit_2_re_3 csplit '$t ../csplit_ten.txt 2 /3/ '"$pieces"
scripted csplit_3_re_1 csplit '$t ../csplit_ten.txt 3 /1/'"$pieces"
scripted csplit_3_re_2 csplit '$t ../csplit_ten.txt 3 /2/'"$pieces"
scripted csplit_re_2_1 csplit '$t ../csplit_ten.txt /2/ 1'"$pieces"
scripted csplit_re_3_2 csplit '$t ../csplit_ten.txt /3/ 2'"$pieces"
scripted csplit_minus_k_3_12 csplit '$t -k ../csplit_ten.txt 3 12'"$pieces"
scripted csplit_minus_k_5_forever csplit '$t -k ../csplit_ten.txt 5 {*}'"$pieces"
scripted csplit_plus_3 csplit '$t ../csplit_ten.txt +3'"$pieces"
scripted csplit_03 csplit '$t ../csplit_ten.txt 03'"$pieces"
scripted csplit_3x csplit '$t ../csplit_ten.txt 3x'"$pieces"
scripted csplit_re_1_forever_4 csplit '$t ../csplit_ten.txt '\''/1/'\'' '\''{*}'\'' 4'"$pieces"
scripted csplit_skip_1_skip_forever csplit '$t ../csplit_ten.txt '\''%1%'\'' '\''{*}'\'''"$pieces"
scripted csplit_skip_0_minus_9_skip_forever csplit '$t ../csplit_ten.txt '\''%[0-9]%'\'' '\''{*}'\'' '"$pieces"
scripted csplit_minus_z_1_1_2 csplit '$t -z ../csplit_ten.txt 1 1 2'"$pieces"
scripted csplit_re_a_i csplit '$t ../csplit_abc.txt '\''/a/I'\'''"$pieces"
scripted csplit_re_a_3 csplit '$t ../csplit_abc.txt '\''/A/'\'''"$pieces"
scripted csplit_minus_e_re_c csplit '$t -E ../csplit_abc.txt /c/'"$pieces"
scripted csplit_a csplit '$t ../csplit_abc.txt '\''|a|'\'''"$pieces"
scripted csplit_re_a_0 csplit '$t ../csplit_abc.txt '\''/a/0'\'''"$pieces"
scripted csplit_re_a_minus_0 csplit '$t ../csplit_abc.txt '\''/a/-0'\'''"$pieces"
scripted csplit_re_a_1_re_a_minus_1 csplit '$t ../csplit_abc.txt '\''/a/1'\'' '\''/a/-1'\'''"$pieces"
scripted csplit_re_5_minus_2_re_5 csplit '$t ../csplit_ten.txt '\''/5/-2'\'' '\''/5/'\'''"$pieces"
scripted csplit_minus_q_re_c csplit '$t -q ../csplit_abc.txt /c/'"$pieces"
scripted csplit_minus_minus_quiet_re_c csplit '$t --quiet ../csplit_abc.txt /c/'"$pieces"
scripted csplit_minus_minus_silent_re_c csplit '$t --silent ../csplit_abc.txt /c/'"$pieces"
scripted csplit_minus_minus_prefix_yy_minus_minus_di csplit '$t --prefix=yy --digits=3 --keep-files --elide-empty-files ../csplit_abc.txt /a/ {*}'"$pieces"
scripted csplit_minus_f_re_c csplit '$t -f '\'''\'' ../csplit_abc.txt /c/'"$pieces"
scripted csplit_re_c_extra_re csplit '$t ../csplit_abc.txt /c/ extra/'"$pieces"
scripted csplit_minus_re_c csplit '$t - /c/ < ../csplit_abc.txt < ../csplit_abc.txt'"$pieces"
scripted csplit_99999999999999999999 csplit '$t ../csplit_ten.txt 99999999999999999999'"$pieces"
scripted csplit_re_apeat_1_re csplit '$t ../csplit_ten.txt '\''/a\{1/'\'''"$pieces"
scripted csplit_re_a_repeat_99999999999999999999 csplit '$t ../csplit_ten.txt '\''/a/'\'' '\''{99999999999999999999}'\'''"$pieces"
scripted csplit_folder_1 csplit '$t ../folder 1'"$pieces"
scripted csplit_re_a_repeat_1_repeat_1 csplit '$t ../csplit_abc.txt /a/ {1} {1}'"$pieces"
scripted csplit_2_repeat_plus_1 csplit '$t ../csplit_abc.txt 2 {+1}'"$pieces"
scripted csplit_re_re csplit '$t ../csplit_abc.txt '\''//'\'' '"$pieces"
scripted csplit_re_a_b_re csplit '$t ../csplit_abc.txt '\''/a/b/'\'''"$pieces"
scripted csplit_its csplit '$t ../csplit_abc.txt "it'\''s"'"$pieces"
scripted csplit_1_x csplit '$t ../csplit_abc.txt 1 x'"$pieces"
scripted csplit_minus_minus_minus_1 csplit '$t -- ../csplit_abc.txt -1'"$pieces"
scripted csplit_locked csplit '$t ../locked.txt 1'"$pieces"
limit csplit_suffix_format 'option -b is not supported yet' $none csplit -b '%03d' a.txt /o/
limit csplit_suppress_matched "option '--suppress-matched' is not supported yet" $none csplit --suppress-matched a.txt /o/
limit csplit_extension 'this csplit refuses' $none csplit a.txt '/a\/b/'
run test_none       $none test
run test_string     $none test hello
run test_empty      $none test ''
run test_n          $none test -n abc
run test_n_empty    $none test -n ''
run test_z          $none test -z ''
run test_z_string   $none test -z a
run test_n_alone    $none test -n
run test_operators_alone $none test -a
run test_parenthesis_alone $none test '('
run test_not_alone  $none test '!'
run test_equal      $none test abc = abc
run test_equal_twice $none test abc == abd
run test_not_equal  $none test abc '!=' abd
run test_equal_empty $none test '' = ''
run test_less       $none test a '<' b
run test_greater    $none test b '>' a
run test_eq         $none test 5 -eq 5
run test_ne         $none test 5 -ne 5
run test_lt         $none test -3 -lt 2
run test_le         $none test 2 -le 2
run test_gt         $none test 10 -gt 9
run test_ge         $none test 9 -ge 10
run test_int_zeros  $none test 007 -eq 7
run test_int_blanks $none test ' +5 ' -eq 5
run test_int_tabs   $none test $'\t7\t' -eq 7
run test_int_negative_zero $none test ' -0 ' -eq '+0'
run test_int_long   $none test 99999999999999999999999 -gt 99999999999999999999998
run test_int_long_negative $none test -99999999999999999999999 -lt -99999999999999999999998
run test_int_invalid $none test 5 -eq ' 5x'
run test_int_empty  $none test 1 -eq ''
run test_int_left_first $none test x -eq y
run test_int_sign_twice $none test +-5 -eq -5
run test_int_quoted $none test "a'b" -eq 1
run test_int_escapes $none test $'a\tb\\\xff' -eq 1
run test_length     $none test -l abc -eq 3
run test_length_right $none test 3 -eq -l abc
run test_length_both $none test -l ab -lt -l abc
run test_length_strings $none test -l abc = x
run test_length_equal_right $none test a = -l b
run test_length_files $none test -l a -nt b
run test_length_files_right $none test a -ot -l b
run test_not        $none test ! a
run test_not_empty  $none test ! ''
run test_not_twice  $none test ! ! a
run test_not_three  $none test ! ! ! a
run test_not_binary $none test ! a = b
run test_not_unary  $none test ! -z a
run test_and        $none test a -a b
run test_and_empty  $none test a -a ''
run test_or         $none test '' -o b
run test_or_empty   $none test '' -o ''
run test_and_or     $none test a -o '' -a ''
run test_or_and     $none test '' -a b -o c
run test_long_and   $none test a -a b -a c -a d -a ''
run test_not_in_and $none test a -a ! '' -a ! ! b
run test_parentheses $none test '(' a ')'
run test_parentheses_binary $none test '(' a = a ')'
run test_parentheses_unary $none test '(' -n a ')'
run test_parentheses_or $none test '(' '' -o a ')' -a b
run test_parentheses_nested $none test '(' '(' a -a b ')' -o '(' '' ')' ')'
run test_parentheses_not $none test ! '(' a = b ')'
run test_parentheses_deep $none test '(' '(' '(' a ')' ')' ')'
run test_parentheses_long $none test a -a '(' b -a c -a d -a '' ')'
run test_parentheses_empty $none test '(' ')'
run test_parentheses_missing $none test a -a '(' b
run test_parentheses_found $none test a -a '(' b -a c d
run test_five       $none test a = a -a b
run test_four_not   $none test ! a = a
run test_three_not  $none test ! -n ''
run test_three_operators $none test = = =
run test_three_and  $none test -a -a -a
run test_two_operators $none test = =
run test_extra      $none test a b c d
run test_extra_five $none test a b c d e
run test_binary_expected $none test a b c
run test_missing    $none test a b
run test_unary_expected $none test -q x
run test_missing_after_not $none test a -a !
run test_missing_after_and $none test a -a b -a
run test_missing_unary $none test a -a -n
run test_file_one_argument $none test -f
run test_file_not   $none test ! -d
run test_file_missing $none test a -a -f
limit_status=2 limit test_file_refused 'file tests are not supported yet' $none test -f a.txt
limit_status=2 limit test_newer_refused 'file tests are not supported yet' $none test a.txt -nt empty.txt
limit_status=2 limit test_terminal_refused 'terminal tests are not supported yet' $none test -t 1
limit_status=2 limit test_deep 'nest more than 16384 deep' $none test $(printf '( %.0s' $(seq 16390)) a
run test_many_parentheses $none test $(printf '( %.0s' $(seq 1000)) a -a b $(printf ') %.0s' $(seq 1000))
run test_terminal_invalid $none test -t x
run bracket_true    $none '[' a ']'
run bracket_false   $none '[' '' ']'
run bracket_empty   $none '[' ']'
run bracket_bracket $none '[' ']' ']'
run bracket_missing $none '['
run bracket_missing_end $none '[' a
run bracket_not_last $none '[' a ']' b
run bracket_int     $none '[' 1 -lt 2 ']'
run bracket_invalid $none '[' x -eq 1 ']'
run bracket_and_or  $none '[' a -a '(' '' -o b ')' ']'
run bracket_parenthesis $none '[' '(' a ']'
run bracket_parenthesis_found $none '[' a -a '(' b ']'
run bracket_extra   $none '[' a b c d ']'
run bracket_help_operand $none '[' --help ']'
run bracket_terminal_invalid $none '[' -t 1x ']'
# (end of expr, test, [)

# printf
run printf_text     $none printf 'hello\n'
run printf_integers $none printf '%d %i %o %u %x %X\n' 42 -42 8 7 255 255
run printf_widths   $none printf '%5d|%-5d|%05d|%5x|%-6o|%3u|\n' -42 -42 -42 255 8 1234
run printf_precision $none printf '%.3d|%5.3d|%-5.3d|%05.3d|%.0d|%5.0d|%.3x|\n' 7 7 7 12 0 0 10
run printf_signs    $none printf '%+d|% d|%+ d|% +d|%-+5d|%+05d|%+.0d|% .0d|%+u|% u|%+x|% o|\n' 1 2 3 4 5 6 0 0 1 2 3 4
run printf_alternate $none printf '%#o|%#.0o|%#5o|%#05o|%#x|%#X|%#08x|%#-8x|%#.5x|%.0x|%#.0x|%#x|\n' 0 0 8 8 255 255 255 255 255 0 0 0
run printf_zero_left $none printf '%0-5d|%-05d|%05.3d|% 05d|\n' 1 2 12 9
run printf_grouping $none printf "%'d|%Id|%'i|%'u|%I5d|%'-5d|\n" 1234567 1 2 3 4 5
run printf_lengths  $none printf '%ld %hhd %lld %jd %zd %td %Ld %llx %hx|%hs|%lc|\n' 1 2 3 4 5 6 7 -1 65536 a b
run printf_strings  $none printf '%s|%5s|%-5s|%.2s|%5.1s|%.0s|%.10s|%-6.2s|\n' abc abc abc abc abc abc abc world
run printf_chars    $none printf '%c|%5c|%-5c|%c|%c|\n' A abc '' xyz 1
run printf_char_empty $none printf '%c%c%c' '' x
run printf_ignored_flags $none printf '%+s|% s|%-s|%+c|% c|%-c|\n' a b c d e f
run printf_star     $none printf '%*d|%-*d|%*s|%-*s|%0*d|\n' 4 1 4 2 3 x 3 y 5 3
run printf_star_negative $none printf '%*d|%-*d|%.*d|\n' -5 3 -5 3 -5 3
run printf_star_precision $none printf '%*.*d|%-*.*s|%.*s|\n' 6 3 5 6 2 hello 1 abc
run printf_star_missing $none printf '%*s|%.*s|%*s|%s|\n' 3
run printf_star_numbers $none printf '%*d|%*d|%*d|\n' '' 3 "'a" 3 0x3 3
run printf_star_junk $none printf '%*d|%d\n' 3x 1 2
run printf_star_big $none printf '%*d|\n' 99999999999 3
run printf_star_huge $none printf '%*d|\n' 99999999999999999999 3
run printf_star_min $none printf '%*c|' -2147483649 a
run printf_precision_big $none printf '%.*d|\n' 99999999999 3
run printf_precision_star_c $none printf '%.*c|' 2147483648 a
run printf_precision_negative $none printf '%.*d|%.*d|' -2147483649 1 -99999999999999999999 1
run printf_write_error $none printf '%2147483648s|%d\c' abc 5
run printf_write_error_star $none printf '%*c|' -2147483648 a
run printf_write_error_precision $none printf '%.*d|%.*s|' 2147483647 1 2147483647 abc
run printf_reuse    $none printf '%s\n' a b c
run printf_reuse_partial $none printf '%s %s\n' a b c
run printf_reuse_mixed $none printf '%s=%d\n' a 1 b
run printf_reuse_star $none printf '%*d|' 2 1 3 2 4
run printf_missing  $none printf 'x%sy%dz%c|%b|%*d|\n'
run printf_extra    $none printf 'x\n' a b
run printf_extra_percent $none printf '%%\n' a
run printf_percent  $none printf '%%%d%%\n' 5
run printf_numbers  $none printf '%d|' '' "'a" '"z' "''" '+5' '-0' '0x1F' '0X1f' '010' '-010' '00' ' 12' $'\t7' 9223372036854775807 -9223372036854775808
run printf_number_bases $none printf '%i|%o|%x|%X|%u|%o|%o|\n' 0x1F 0x1F 0x1F 0x1F 0x1F 07 0777
run printf_character_rest $none printf '%d|%x|\n' "'ab" $'"\xc3\xa9'
run printf_character_alone $none printf '%d|%d|' "'" '"'
run printf_junk     $none printf '%d|' abc '-' '+' ' ' '+-3' '- 1' '--1'
run printf_partly   $none printf '%d|%x|%d|%d|%d|' '12 ' 1x 0x 0xg 08
run printf_quoting  $none printf '%d|' $'a\nb"\\\x80\x01\x7f\t z' "it's"
run printf_range    $none printf '%d|%d|%d|%d|' 9223372036854775808 -9223372036854775809 99999999999999999999 0xffffffffffffffff
run printf_unsigned $none printf '%u|%x|%o|%X|\n' -1 -1 -1 -255
run printf_unsigned_edges $none printf '%u|' -18446744073709551615 18446744073709551615 0xffffffffffffffff 01777777777777777777777
run printf_unsigned_range $none printf '%u|' -18446744073709551616 18446744073709551616 02000000000000000000000
run printf_warnings_go_on $none printf '%d %d\n' 1 x 3
run printf_escapes  $none printf 'a\\b\"c\a\b\e\f\n\r\t\v|\q\%\'
run printf_octal    $none printf 'x\0101\101\1234\08\777\0|'
run printf_hex      $none printf '\x41\x4g\xff\x0|'
run printf_unicode  $none printf "\\u00e9|\\u0041|\\U0001F600|\\u0024\\u0040\\u0060|\\u009f|\\U00000041|\\U000000a0|\\U7fffffff|\\uFFFF|\\u0000|"
run printf_backslash_end $none printf 'abc\'
run printf_backslash_alone $none printf '\'
run printf_hex_missing $none printf 'a\xq'
run printf_unicode_missing $none printf "a\\u12"
run printf_unicode_long_missing $none printf "a\\U0001F60"
run printf_surrogate $none printf "a\\ud800"
run printf_surrogate_long $none printf "a\\U0000DFFF"
run printf_stop     $none printf 'a\cb'
run printf_stop_later $none printf '%d\c%d' 1 2
run printf_stop_warned $none printf '%d %b\n' x 'q\c' y
run printf_b        $none printf '%b|' '\0101\101\0\08\1234\x41\x4g\xff' 'a\\b' '\"' "\\'" '\e\f\n\t' '\z' 'end\'
run printf_b_unicode $none printf '%b|' "\\u00e9\\U0001F600\\u0041"
run printf_b_stop   $none printf '%b|%s' 'a\cb' never
run printf_b_bad    $none printf '%b' '\q\x\u12'
run printf_b_mixed  $none printf '%b %s\n' 'a\tb' 'c\td' e
run printf_dashdash $none printf -- '%s\n' a
run printf_dashes_only $none printf --
run printf_dash_format $none printf -x
run printf_long_format $none printf --help2
run printf_missing_operand $none printf
run printf_invalid  $none printf '%y\n' a
run printf_invalid_after $none printf 'abc%'
run printf_invalid_flags $none printf '%#d'
run printf_invalid_grouping $none printf "%'x"
run printf_invalid_zero $none printf '%0s'
run printf_invalid_zero_c $none printf '%-0c'
run printf_invalid_alternate $none printf '%#s'
run printf_invalid_precision $none printf '%.c'
run printf_invalid_width $none printf '%5'
run printf_invalid_length $none printf '%l'
run printf_invalid_percent $none printf '%5%|'
run printf_invalid_star_percent $none printf '%*%|' 3
run printf_invalid_positional $none printf '%1$d\n' 1
run printf_invalid_b_width $none printf '%5b|' ab
run printf_invalid_dot $none printf '%.2%'
run printf_invalid_star $none printf '%*y' 5
run printf_big_fields $none printf '%70000d|%-70001s|%.70002d|' 1 x 5
run printf_long_argument $none printf "%s|%d|$(head -c 60000 /dev/zero | tr '\0' f)\n" "$(head -c 65536 /dev/zero | tr '\0' a)" 7

# numfmt
printf '1000\n  2000\n3000 4000 5000\n\t1048576 x\n\n-1500\n' > numfmt_lines.txt
printf 'size name\n----\n1000 a\n1024 b\n2000000 c' > numfmt_header.txt
printf '1000\n2000\nx\n3000\n1K\n4000\n' > numfmt_bad.txt
printf '1000\0002000 3000\0004000' > numfmt_zero.txt
printf '1000\0002000\n3000\n' > numfmt_nul.txt
printf 'a:1000:2000\n:5000::\n1000' > numfmt_colons.txt
printf '1000\n0.5\n' > numfmt_decimal.txt
awk 'BEGIN { v = 1; for (i = 0; i < 6000; i++) { printf "%d %d\n", v, i * 977; v = (v * 7 + i) % 4000000000000000000 } }' > numfmt_big.txt
head -c 1100000 /dev/zero | tr '\0' 1 > numfmt_long_line.txt
boundaries='0 1 9 10 99 100 999 1000 1001 1023 1024 1025 1049 1050 1051 1099 1100 1500 1949 1950 1951 9899 9900 9901 9949 9950 9951 9999 10000 10001 10239 10240 10241 99999 100000 999000 999001 999499 999500 999501 999999 1000000 1048575 1048576 1048577 10485759 10485760'
large='999999999 1000000000 1073741823 1073741824 999999999999999999 1000000000000000000 1152921504606846975 1152921504606846976 9223372036854775807 9223372036854775808 18446744073709551615 18446744073709551616 99999999999999999999 123456789012345678901234567890 999999999999999999999999999999999'
run numfmt_none     $none numfmt 0 1 999 1000 1024 123456789 0012 -- -5 -0
run numfmt_to_si    $none numfmt --to=si $boundaries
run numfmt_to_iec   $none numfmt --to=iec $boundaries
run numfmt_to_iec_i $none numfmt --to=iec-i $boundaries
run numfmt_to_none  $none numfmt --to=none $boundaries
run numfmt_to_si_large $none numfmt --to=si $large
run numfmt_to_iec_large $none numfmt --to=iec $large
run numfmt_to_iec_i_large $none numfmt --to=iec-i $large
run numfmt_long_double $none numfmt --to=iec 3804640965202595020 3804640965202595021 3804640965202595022
run numfmt_negative $none numfmt --to=si -- -1 -9 -999 -1000 -1001 -1050 -1051 -1500 -9949 -9950 -9999 -10000 -999500 -1048576 -9223372036854775807
run numfmt_negative_iec $none numfmt --to=iec-i -- -1023 -1024 -1025 -1048576 -10240 -1152921504606846976
run numfmt_round_up $none numfmt --to=si --round=up 1001 1049 1050 1051 1949 1950 9950 9951 999499 999500 999501 -- -1001 -1050 -1951 -999500
run numfmt_round_down $none numfmt --to=si --round=down 1001 1049 1050 1051 1949 1950 9950 9951 999499 999500 999501 -- -1001 -1050 -1951 -999500
run numfmt_round_from_zero $none numfmt --to=si --round=from-zero 1001 1050 1951 999500 -- -1001 -1050 -1951
run numfmt_round_towards_zero $none numfmt --to=si --round=towards-zero 1001 1049 1050 1051 1949 1950 9950 9951 999499 999500 999501 -- -1001 -1050 -1951 -999500
run numfmt_round_nearest $none numfmt --to=si --round=nearest 1001 1049 1050 1051 1949 1950 1951 9949 9950 9951 999499 999500 999501 -- -1001 -1050 -1051 -1951 -999500
run numfmt_round_iec $none numfmt --to=iec --round=nearest 1075 1076 1126 10291 1048051 1048576
run numfmt_round_short $none numfmt --to=si --round n 1050 --round=t 1950 --round=d 1001
run numfmt_round_unscaled $none numfmt --to-unit=1000 --round=nearest 1499 1500 1501 2500 -- -1500 -2500
run numfmt_from_si  $none numfmt --from=si 0K 1K 1M 1G 1T 1P 1E 9E 1Z 5 1023K
run numfmt_from_iec $none numfmt --from=iec 1K 1M 1G 1T 1P 1E 7E 5 1023K
run numfmt_from_iec_i $none numfmt --from=iec-i 1Ki 1Mi 5Ki 3Gi
run numfmt_from_auto $none numfmt --from=auto 1K 1Ki 1M 1Mi 5 10Gi 2Ei
run numfmt_from_to  $none numfmt --from=si --to=iec 1K 1M 1G 999Q
run numfmt_from_to_iec $none numfmt --from=iec --to=si 1K 1M 1G 1E 512Q
run numfmt_from_auto_to $none numfmt --from=auto --to=iec-i 1K 1Ki 1023Ki 1024Ki 1Qi
run numfmt_from_iec_i_to $none numfmt --from=iec-i --to=iec-i 1Ki 1023Mi 1048575Ki 0Ki
run numfmt_from_blank $none numfmt -d , --from=si '1 K' '2	M'
printf '50 ,7\n60 \n7 \n' > numfmt_trailing.txt
run numfmt_trailing_blank numfmt_trailing.txt numfmt -d , --from=si --invalid=warn
run numfmt_trailing_blank_none numfmt_trailing.txt numfmt -d , --invalid=warn
run numfmt_trailing_suffix $none numfmt -d , --from=si --suffix=iB '1 iB'
run numfmt_trailing_suffix_i $none numfmt -d , --from=iec-i --suffix=xi --invalid=warn '1 xi' '2 iB'
run numfmt_trailing_auto $none numfmt -d , --from=auto --suffix=Bi '5 Bi'
run numfmt_quetta   $none numfmt --from=si --to=si 999Q 1000Q
run numfmt_quetta_iec $none numfmt --from=iec --to=iec 1023Q 1024Q
run numfmt_quetta_error $none numfmt --to=si 999600000000000000000000000000000 999400000000000000000000000000000
run numfmt_quetta_down $none numfmt --to=si --round=down 999600000000000000000000000000000
run numfmt_too_large $none numfmt 99999999999999999999
run numfmt_too_large_from $none numfmt --from=si 1Z
run numfmt_too_large_negative $none numfmt -- -123456789012345678901
run numfmt_too_large_huge $none numfmt --from=iec --from-unit=18446744073709551615 --invalid=warn 999999999999999999999999999999999Q 1Q -- -7Q
run numfmt_beyond_huge $none numfmt --from=iec --from-unit=18446744073709551615 --to=si --invalid=fail 999999999999999999999999999999999Q 1Q
run numfmt_unscaled_edge $none numfmt 9999999999999999999 10000000000000000000
run numfmt_digits   $none numfmt --to=si 000000000000000000000000000000000000000001 999999999999999999999999999999999
run numfmt_digits_over $none numfmt --to=si 1000000000000000000000000000000000
run numfmt_digits_fraction $none numfmt 1.0000000000000000000000000000000001111111111111111111111111111111111
run numfmt_suffix   $none numfmt --suffix=B --to=si 1000 2000B 'B' 3000BB
run numfmt_suffix_from $none numfmt --suffix=B --from=iec 1KB 2K 3MB
run numfmt_suffix_long $none numfmt --suffix="$(head -c 140 /dev/zero | tr '\0' x)" --to=si 1000 123
run numfmt_suffix_bad $none numfmt --suffix=B 1xB
run numfmt_padding  $none numfmt --padding=10 --to=si 1000 1048576 12345678901
run numfmt_padding_left $none numfmt --padding=-10 --to=iec 1000 1048576
run numfmt_padding_narrow $none numfmt --padding=3 123456 --to=si
run numfmt_padding_suffix $none numfmt --padding=8 --suffix=B 1000
run numfmt_padding_space $none numfmt --padding ' +7' 42
run numfmt_auto_padding $none numfmt --to=si '  1000' '1000' $'\t1000000' '1000  2000'
run numfmt_stdin    numfmt_lines.txt numfmt --to=si
run numfmt_stdin_fields numfmt_lines.txt numfmt --to=si --field=2-
run numfmt_stdin_padding numfmt_lines.txt numfmt --to=iec --padding=-8 --field=1,3
run numfmt_stdin_empty $none numfmt
run numfmt_stdin_partial partial.txt numfmt
run numfmt_stdin_big numfmt_big.txt numfmt --to=si --field=-
run numfmt_stdin_big_iec numfmt_big.txt numfmt --to=iec-i --round=nearest --field 2
run numfmt_header   numfmt_header.txt numfmt --header=2 --to=si
run numfmt_header_one numfmt_header.txt numfmt --header --to=iec
run numfmt_header_many numfmt_header.txt numfmt --header=99
run numfmt_header_operands numfmt_header.txt numfmt --header=1 1000 --to=si
run numfmt_header_big numfmt_header.txt numfmt --header=18446744073709551615
run numfmt_header_bad $none numfmt --header=0
run numfmt_header_word $none numfmt --header=x
run numfmt_header_negative $none numfmt --header=-1
run numfmt_header_empty $none numfmt --header=
run numfmt_header_huge $none numfmt --header=18446744073709551616
run numfmt_field    $none numfmt --to=si --field=2 '1000 2000 3000'
run numfmt_field_list $none numfmt --to=si --field 1,3 '1000 2000 3000 4000'
run numfmt_field_open $none numfmt --to=si --field=-2 '1000 2000 3000'
run numfmt_field_all $none numfmt --to=si --field=- '1000 2000 3000'
run numfmt_field_blanks $none numfmt --to=si --field='1 3' '1000 2000 3000'
run numfmt_field_dash_end $none numfmt --to=si --field=3,- '1000 2000 3000'
run numfmt_field_zero $none numfmt --field=0 1
run numfmt_field_zero_range $none numfmt --field=0-2 1
run numfmt_field_range_twice $none numfmt --field=1-2-3 1
run numfmt_field_decreasing $none numfmt --field=3-1 1
run numfmt_field_bad $none numfmt --field=1,x2 1
run numfmt_field_empty $none numfmt --field= 1
run numfmt_field_large $none numfmt --field=1,18446744073709551615,2 1
run numfmt_field_largest $none numfmt --field=18446744073709551614 1
run numfmt_field_twice $none numfmt --field=1 --field=2 1
run numfmt_delimiter numfmt_colons.txt numfmt -d: --field=2,3 --to=si
run numfmt_delimiter_long $none numfmt --delimiter=: --to=si --padding=6 '1000:2000'
run numfmt_delimiter_nul $none numfmt -d '' --to=si 1000 '1000 2000'
run numfmt_delimiter_bad $none numfmt -d ab 1
run numfmt_delimiter_missing $none numfmt 1 -d
run numfmt_zero     numfmt_zero.txt numfmt -z --to=si --field=-
run numfmt_zero_header numfmt_zero.txt numfmt -z --header=2
run numfmt_nul_line numfmt_nul.txt numfmt --to=si
run numfmt_tab      $none numfmt --to=si $'1000\t2000' --field=2
run numfmt_abort    numfmt_bad.txt numfmt --to=si
run numfmt_fail     numfmt_bad.txt numfmt --to=si --invalid=fail
run numfmt_warn     numfmt_bad.txt numfmt --to=si --invalid=warn
run numfmt_ignore   numfmt_bad.txt numfmt --to=si --invalid=ignore
run numfmt_invalid_fields $none numfmt --invalid=fail --field=- 'x 1000 y'
run numfmt_bad_number $none numfmt x
run numfmt_empty_number $none numfmt ''
run numfmt_dash_number $none numfmt -- - --5
run numfmt_plus     $none numfmt +5
run numfmt_bad_suffix $none numfmt 1x
run numfmt_rejected_suffix $none numfmt 1K
run numfmt_trailing $none numfmt --from=si 1Kx
run numfmt_trailing_b $none numfmt --from=si 1KB
run numfmt_trailing_i $none numfmt --from=iec 1Ki
run numfmt_auto_i   $none numfmt --from=auto 1i
run numfmt_missing_i $none numfmt --from=iec-i 1K
run numfmt_missing_i_plain $none numfmt --from=iec-i 5
run numfmt_iec_i_bad $none numfmt --from=iec-i 1i
run numfmt_quote    $none numfmt "a'b\\c"
run numfmt_quote_bytes $none numfmt $'x\001\200y\x7f'
run numfmt_quote_controls $none numfmt -d , $'\a\b\f\n\r\v'
run numfmt_points   $none numfmt --invalid=warn . .. 1. 1..5 1.5.3 1.-5 1.K -- -.x -1.x
run numfmt_unit_from $none numfmt --from-unit=1K 1 5 --to=si
run numfmt_unit_to  $none numfmt --to-unit=1Ki 1023 1024 2049 --round=up
run numfmt_unit_both $none numfmt --from-unit=3 --to-unit=7 10 100 1000000
run numfmt_unit_ki   $none numfmt --from-unit=Ki 1
run numfmt_unit_k    $none numfmt --from-unit=K 1
run numfmt_unit_plus $none numfmt --from-unit=' +2M' 1
run numfmt_unit_largest $none numfmt --from-unit=18446744073709551615 --to=si 1 1000
run numfmt_unit_tiny $none numfmt --to-unit=18446744073709551615 --to=si 1 -- -1
run numfmt_unit_negative_zero $none numfmt --to=si --to-unit=100 -- -5 5
run numfmt_unit_bad $none numfmt --from-unit=0 1
run numfmt_unit_bad_word $none numfmt --to-unit=x 1
run numfmt_unit_kb  $none numfmt --from-unit=1KB 1
run numfmt_unit_kib $none numfmt --from-unit=1KiB 1
run numfmt_unit_i   $none numfmt --from-unit=5i 1
run numfmt_unit_over $none numfmt --from-unit=16Ei 1
run numfmt_unit_negative $none numfmt --to-unit=-5 1
run numfmt_unit_space $none numfmt --to-unit='5 ' 1
run numfmt_unit_lone_i $none numfmt --from-unit=i 1
run numfmt_grouping $none numfmt --grouping 1000000 1234
run numfmt_grouping_to $none numfmt --grouping --to=si 1
run numfmt_grouping_value $none numfmt --grouping=x 1
run numfmt_format_missing $none numfmt --format
run numfmt_bad_option $none numfmt -x 1
run numfmt_negative_option $none numfmt -5
run numfmt_bad_long $none numfmt --bogus 1
run numfmt_ambiguous $none numfmt --f=si 1
run numfmt_ambiguous_to $none numfmt --t=si 1
run numfmt_prefix   $none numfmt --fr=si --to-u=1 --pad=5 1K
run numfmt_missing_to $none numfmt 1 --to
run numfmt_bad_to   $none numfmt --to=x 1
run numfmt_ambiguous_value $none numfmt --to=i 1
run numfmt_empty_value $none numfmt --to= 1
run numfmt_bad_from $none numfmt --from=bogus 1
run numfmt_bad_round $none numfmt --round=x 1
run numfmt_bad_invalid $none numfmt --invalid=x 1
run numfmt_value_quote $none numfmt --to="it's" 1
run numfmt_padding_zero $none numfmt --padding=0 1
run numfmt_padding_word $none numfmt --padding=x 1
run numfmt_padding_over $none numfmt --padding=9223372036854775808 1
run numfmt_padding_min $none numfmt --padding=-9223372036854775808 1
run numfmt_order    $none numfmt --to=x --bogus 1
run numfmt_dashdash $none numfmt --to=si -- -1500 --to=iec
run numfmt_option_after $none numfmt 1000 --to=si 2000
limit numfmt_decimal 'decimal numbers are not supported yet' $none numfmt 1.5
limit numfmt_decimal_suffix 'decimal numbers are not supported yet' $none numfmt --from=si 1.5K
limit numfmt_decimal_stdin 'decimal numbers are not supported yet' numfmt_decimal.txt numfmt --invalid=ignore
limit numfmt_line_limit 'longer than 1048576 bytes' numfmt_long_line.txt numfmt
limit numfmt_field_ranges 'field ranges are not supported' $none numfmt --field="$(seq -s, 1 1025)" 1
# (end of numfmt)

echo "coreutils compared with GNU: $pass same, $fail different"
[ $fail = 0 ] || { echo "different:$failed"; exit 1; }
