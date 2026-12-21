#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# test.sh HOST ARCHIVE: unpacks the archive of HOST, compiles every test of tests/c for every target with
# nothing but `clang --target=<triple>`, and runs those this machine can run (runs_here).
# It runs on bash 3.2 too (macOS): no mapfile, no associative arrays.

set -euo pipefail

host=$1
archive=$2
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$ROOT/work/test-$host
rm -rf "$work"
mkdir -p "$work/bin"

toml_get() {
    awk -v section="[$2]" -v key="$3" '
        /^\[/ { inside = ($0 == section); next }
        inside && $1 == key && $2 == "=" {
            value = $0
            sub(/^[^=]*=[ \t]*"/, "", value)
            sub(/"[ \t]*$/, "", value)
            print value
            exit
        }' "$1"
}

# runs_here TARGET: whether this machine runs the programs of TARGET: its own, the 32 bit ones of the
# same family, the x64 ones on Windows arm64 and under Rosetta, the arm Linux ones through qemu-user
# when binfmt has it, and WebAssembly with wasmtime.
runs_here() {
    case $host:$1 in
        "$host:$host" | linux-x64:linux-x86 | windows-x64:windows-x86) return 0 ;;
        windows-arm64:windows-x64 | windows-arm64:windows-x86) return 0 ;;
        *:wasi-wasm32) command -v wasmtime > /dev/null ;;
        macos-arm64:macos-x64) arch -x86_64 /usr/bin/true 2> /dev/null ;;
        linux-x64:linux-arm64) [ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ] ;;
        linux-x64:linux-arm) [ -e /proc/sys/fs/binfmt_misc/qemu-arm ] ;;
        # linux-x64:linux-s390x) [ -e /proc/sys/fs/binfmt_misc/qemu-s390x ] ;;
        *) return 1 ;;
    esac
}

tar -xJf "$archive" -C "$work"
toolchain=$(echo "$work"/baul-*)
clang=$toolchain/bin/clang
[ -x "$clang" ] || clang=$toolchain/bin/clang.exe
"$clang" --version

failed=0
targets=$(awk '/^\[[^.]*\]$/ { name = $0; gsub(/[\[\]]/, "", name); print name }' "$toolchain/targets.toml")
for target in $targets; do
    triple=$(toml_get "$toolchain/targets.toml" "$target" triple)
    skip=" $(toml_get "$toolchain/targets.toml" "$target" skip) "
    ext=
    run=
    case $triple in
        *mingw*) ext=.exe ;;
        wasm*) ext=.wasm run=wasmtime ;;
    esac
    for source in "$ROOT"/tests/c/*.c; do
        test=$(basename "$source" .c)
        case $skip in *" $test "*) echo "skip         $target $test" && continue ;; esac
        # <libc>-<name>.c is a test of the targets of that libc only.
        case $test in *-*) [ "${test%%-*}" = "$(toml_get "$toolchain/targets.toml" "$target" libc)" ] || continue ;; esac
        out=$work/bin/$target-$test$ext
        flags=
        # mingw links winpthreads by itself (cfg/mingw.cfg): its thread test has no -pthread, to show it.
        case $test:$triple in
            thread:*mingw*) ;;
            thread:*) flags=-pthread ;;
        esac
        start=$(date +%s)
        if ! "$clang" --target="$triple" -O2 $flags "$source" -o "$out"; then
            echo "FAIL compile $target $test"
            failed=1
            continue
        fi
        echo "ok   compile $target $test ($(($(date +%s) - start)) s, $(wc -c < "$out" | tr -d ' ') bytes)"
        if runs_here "$target"; then
            status=0
            result=$($run "$out") || status=$?
            if [ $status = 0 ] && [ "$result" = "ok $test" ]; then
                echo "ok   run     $target $test"
            else
                echo "FAIL run     $target $test: exit $status, output '$result'"
                failed=1
            fi
        fi
    done
done
command -v file > /dev/null && file "$work"/bin/* || true
exit $failed
