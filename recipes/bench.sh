#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# bench.sh: how fast and how big three clangs of the same machine are: the one of the LLVM release
# (the builder), the one recipes/llvm.sh built (out/llvm), and xclang's. Each compiles SQLite's
# amalgamation, preprocessed once so that every clang reads the same text, at -O0 and -O2 with -c,
# the best of 3 runs. The size is that of the files clang, ld.lld and dsymutil are, once each, as
# they are and compressed with xz -9. The table goes to stdout and, in the CI, to the run's summary.

source "$(dirname "$0")/lib.sh"

official=$(builder)
ours=$OUT/llvm
[ -x "$ours/bin/clang" ] || fail "no $ours/bin/clang: run recipes/llvm.sh first"
xclang=$WORK/xclang
[ -x "$xclang/bin/clang" ] || extract "$(fetch "$(version bench xclang_url)" "$(version bench xclang_sha256)")" "$xclang"

bench=$WORK/bench
rm -rf "$bench"
mkdir -p "$bench"
unzip -q -j -o "$(fetch "$(version bench sqlite_url)" "$(version bench sqlite_sha256)")" '*/sqlite3.c' -d "$bench"
"$official/bin/clang" -E -P "$bench/sqlite3.c" -o "$bench/sqlite.i"

# best DIR OPT: the fastest of 3 compiles, in ms.
best() {
    local min= ms start
    for _ in 1 2 3; do
        start=$(date +%s%N)
        "$1/bin/clang" --no-default-config -c "$2" -w -x c "$bench/sqlite.i" -o "$bench/out.o"
        ms=$(( ($(date +%s%N) - start) / 1000000 ))
        if [ -z "$min" ] || [ "$ms" -lt "$min" ]; then min=$ms; fi
    done
    echo "$min"
}

# size DIR: the MB of the files of clang, ld.lld and dsymutil (each file once), as they are and xz -9.
size() {
    local files=() tool file
    for tool in clang ld.lld dsymutil; do
        [ -e "$1/bin/$tool" ] || continue
        file=$(readlink -f "$1/bin/$tool")
        case " ${files[*]-} " in *" $file "*) ;; *) files+=("$file") ;; esac
    done
    local raw packed
    raw=$(cat "${files[@]}" | wc -c)
    packed=$(cat "${files[@]}" | xz -T0 -9 | wc -c)
    echo "$(( raw / 1048576 )) MB | $(( packed / 1048576 )) MB"
}

{
    echo "| clang | version | -O0 | -O2 | clang + lld + dsymutil | xz -9 |"
    echo "|---|---|---|---|---|---|"
    for entry in "LLVM release:$official" "baul's own:$ours" "xclang:$xclang"; do
        name=${entry%%:*}
        dir=${entry#*:}
        v=$("$dir/bin/clang" --version | sed -n 's/.*clang version \([^ ]*\).*/\1/p' | head -1)
        echo "| $name | $v | $(best "$dir" -O0) ms | $(best "$dir" -O2) ms | $(size "$dir") |"
    done
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
