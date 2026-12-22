#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# mingw.sh TARGET: the mingw-w64 sysroot of TARGET in out/targets/TARGET/<triple>/{include,lib}, taken
# from an llvm-mingw release (mingw-w64 with UCRT, winpthreads), and its compiler-rt builtins. Clang's
# MinGW driver reads <sysroot>/<triple>/include and <sysroot>/<triple>/lib when it cross compiles.

source "$(dirname "$0")/lib.sh"

name=$1
triple=$(target "$name" triple)
runtime=$(target "$name" runtime)
arch=$(target "$name" arch)
[ "$(target "$name" libc)" = mingw ] || fail "$name is not a mingw target"

src=$WORK/src/llvm-mingw-$(version llvm-mingw version)
if [ ! -d "$src/$triple" ]; then
    rm -rf "$src"
    extract "$(fetch "$(version llvm-mingw url)" "$(version llvm-mingw sha256)")" "$src" \
        --exclude='*/bin/*' --exclude='*/share/*'
    # Of share only the licenses of mingw-w64 (the same in every <triple>/share/mingw32).
    extract "$(fetch "$(version llvm-mingw url)" "$(version llvm-mingw sha256)")" "$src" '*/share/mingw32/COPYING*'
fi

dest=$OUT/targets/$name/$triple
rm -rf "$OUT/targets/$name"
mkdir -p "$dest"
# The headers of every mingw target are in generic-w64-mingw32/include, linked from each <triple>/include:
# copied here as files, so the archive carries no link.
cp -rL "$src/$triple/include" "$dest/include" 2>/dev/null || cp -rL "$src/generic-w64-mingw32/include" "$dest/include"
cp -rL "$src/$triple/lib" "$dest/lib"
# Only static libraries and import libraries: the DLLs of the toolchain itself stay out.
find "$dest/lib" -type f ! -name '*.a' ! -name '*.o' -delete
# C only, with UCRT: libc++, libc++abi and libunwind (cfg/mingw.cfg says --unwindlib=none) stay out, as
# the C++ headers do, and so do the import libraries of the older CRTs (msvcr*, msvcp*), which a UCRT
# program must not link, and the IDL sources of the COM headers, for midl, not for clang.
rm -rf "$dest/include/c++"
find "$dest/lib" -type f \( -name 'libc++*' -o -name 'libunwind*' -o -name 'libmsvcr[0-9]*' -o -name 'libmsvcp[0-9]*' \) -delete
find "$dest/include" -type f -name '*.idl' -delete

builtins=$(find "$src/lib/clang" -name "libclang_rt.builtins-$arch.a" | head -n 1)
[ -n "$builtins" ] || fail "no compiler-rt builtins for $arch in llvm-mingw"
mkdir -p "$OUT/resource/lib/$runtime"
cp "$builtins" "$OUT/resource/lib/$runtime/libclang_rt.builtins.a"

mkdir -p "$OUT/licenses/llvm-mingw"
for file in "$src"/LICENSE* "$src"/COPYING*; do
    [ -f "$file" ] && cp "$file" "$OUT/licenses/llvm-mingw/"
done
mkdir -p "$OUT/licenses/mingw-w64"
cp "$src/$triple"/share/mingw32/COPYING* "$OUT/licenses/mingw-w64/"
log "mingw sysroot of $name in $dest"
