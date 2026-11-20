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
# a summary; the exit status is 1 if any case differs.

set -u
here=$(cd "$(dirname "$0")/.." && pwd)
stage0="$here/../../language/stage0"
lane=${LANE:-$stage0/target/release/lane.exe}
[ -x "$lane" ] || lane="$stage0/target/release/lane"
bin="$here/build/linux"
verbose=0
[ "${1:-}" = "-v" ] && verbose=1
export LC_ALL=C

tools="true false echo yes cat head wc basename dirname seq"

if [ "${LANE_SKIP_BUILD:-0}" != 1 ]; then
    mkdir -p "$bin"
    # Relative paths: a Windows `lane.exe` sees this folder as its own.
    (cd "$here" && for t in $tools; do
        "$lane" build "$t.lane" --start main --target linux-x86-64 -o "build/linux/$t" 2>/dev/null ||
            { echo "build failed: $t"; "$lane" build "$t.lane" --start main --target linux-x86-64 -o "build/linux/$t"; exit 1; }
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

run dirname         $none dirname /usr/lib/file.txt
run dirname_many    $none dirname a/b/ //x/ x//y a / // '' ./a ../b/
run dirname_none    $none dirname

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

echo "coreutils compared with GNU: $pass same, $fail different"
[ $fail = 0 ] || { echo "different:$failed"; exit 1; }
