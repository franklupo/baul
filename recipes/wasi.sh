#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# wasi.sh TARGET: the WASI sysroot of TARGET in out/targets/TARGET/{include,lib}/<sysroot dir>, taken
# from a wasi-sdk release (wasi-libc, C only: no libc++), and its compiler-rt builtins. Clang's WASI
# driver reads <sysroot>/include/<triple> and <sysroot>/lib/<triple>.

source "$(dirname "$0")/lib.sh"

name=$1
triple=$(target "$name" triple)
runtime=$(target "$name" runtime)
[ "$(target "$name" libc)" = wasi ] || fail "$name is not a wasi target"

src=$WORK/src/wasi-sysroot-$(version wasi-sdk version)
if [ ! -d "$src/lib/$triple" ]; then
    rm -rf "$src"
    extract "$(fetch "$(version wasi-sdk sysroot_url)" "$(version wasi-sdk sysroot_sha256)")" "$src"
fi
rt=$WORK/src/wasi-libclang_rt-$(version wasi-sdk version)
if [ ! -d "$rt/$runtime" ]; then
    rm -rf "$rt"
    extract "$(fetch "$(version wasi-sdk builtins_url)" "$(version wasi-sdk builtins_sha256)")" "$rt"
fi

built_with=$(sed -n 's/^llvm-version: *//p' "$src/VERSION")
[ "$built_with" = "$(version wasi-sdk llvm_version)" ] ||
    fail "wasi-sdk was built with LLVM $built_with, versions.toml says $(version wasi-sdk llvm_version)"

dest=$OUT/targets/$name
rm -rf "$dest"
mkdir -p "$dest/include" "$dest/lib"
# Since wasi-sdk 35 the headers that every target shares are in include/, and include/<triple>, which
# clang reads first, holds only those of the target: both are copied, without the C++ headers and the
# folders of the other targets.
find "$src/include" -mindepth 1 -maxdepth 1 ! -name 'c++' ! -name 'wasm32-*' -exec cp -rL {} "$dest/include/" \;
cp -rL "$src/include/$triple" "$dest/include/$triple"
cp -rL "$src/lib/$triple" "$dest/lib/$triple"
# C only: libc++ and libc++abi stay out, as the C++ headers (include/c++) do.
find "$dest/lib/$triple" -name 'libc++*' -delete

[ -f "$rt/$runtime/libclang_rt.builtins.a" ] || fail "no compiler-rt builtins for $runtime in wasi-sdk"
mkdir -p "$OUT/resource/lib/$runtime"
cp "$rt/$runtime/libclang_rt.builtins.a" "$OUT/resource/lib/$runtime/"

mkdir -p "$OUT/licenses/wasi-libc"
for pin in $(version wasi-sdk licenses); do
    file=${pin%%:*}
    cp "$(fetch "$(version wasi-sdk license_url)$file" "${pin#*:}" "wasi-libc-$file")" "$OUT/licenses/wasi-libc/$file"
done
log "wasi sysroot of $name in $dest"
