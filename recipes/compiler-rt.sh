#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# compiler-rt.sh TARGET: the compiler-rt builtins of TARGET in out/resource/lib/<runtime>, where clang
# looks for them under its resource folder. Linux targets get the crtbegin/crtend objects too.
# mingw and wasi targets take the builtins of their SDK (recipes/mingw.sh, wasi.sh); darwin targets
# need none, because libSystem carries them on the Mac.

source "$(dirname "$0")/lib.sh"

name=$1
triple=$(target "$name" triple)
runtime=$(target "$name" runtime)

case $(target "$name" libc) in
    mingw | darwin | wasi)
        log "compiler-rt of $name: none to build"
        exit 0
        ;;
esac

llvm=$(builder)
src=$WORK/src/llvm-project-$LLVM_VERSION
if [ ! -d "$src/third-party/siphash" ]; then
    rm -rf "$src"
    extract "$(fetch "$(version llvm source_url)" "$(version llvm source_sha256)")" "$src" \
        "llvm-project-$LLVM_VERSION.src/compiler-rt/*" "llvm-project-$LLVM_VERSION.src/cmake/*" \
        "llvm-project-$LLVM_VERSION.src/llvm/cmake/*" "llvm-project-$LLVM_VERSION.src/llvm/LICENSE.TXT" \
        "llvm-project-$LLVM_VERSION.src/third-party/siphash/*"
fi

build=$WORK/build/compiler-rt-$name
install=$WORK/install/compiler-rt-$name
rm -rf "$build" "$install"
cmake -G "Unix Makefiles" -S "$src/compiler-rt/lib/builtins" -B "$build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER="$llvm/bin/clang" -DCMAKE_ASM_COMPILER="$llvm/bin/clang" \
    -DCMAKE_CXX_COMPILER="$llvm/bin/clang++" -DCMAKE_CXX_COMPILER_TARGET="$triple" \
    -DCMAKE_CXX_FLAGS="--no-default-config" \
    -DCMAKE_AR="$llvm/bin/llvm-ar" -DCMAKE_RANLIB="$llvm/bin/llvm-ranlib" -DCMAKE_NM="$llvm/bin/llvm-nm" \
    -DCMAKE_C_COMPILER_TARGET="$triple" -DCMAKE_ASM_COMPILER_TARGET="$triple" \
    -DCMAKE_C_FLAGS="--no-default-config" -DCMAKE_ASM_FLAGS="--no-default-config" \
    -DCMAKE_SYSROOT="$OUT/targets/$name" \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DCOMPILER_RT_DEFAULT_TARGET_ONLY=ON \
    -DCOMPILER_RT_BUILD_BUILTINS=ON \
    -DCOMPILER_RT_BUILD_CRT=ON \
    -DCOMPILER_RT_EXCLUDE_ATOMIC_BUILTIN=OFF \
    -DCOMPILER_RT_INCLUDE_TESTS=OFF \
    -DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=ON \
    -DCOMPILER_RT_INSTALL_PATH="$install"
cmake --build "$build" -j"$(nproc)"
cmake --install "$build"

mkdir -p "$OUT/resource/lib/$runtime"
found=0
while IFS= read -r file; do
    cp "$file" "$OUT/resource/lib/$runtime/"
    found=1
done < <(find "$install" -type f \( -name 'libclang_rt.builtins*.a' -o -name 'clang_rt.crt*.o' \))
[ $found = 1 ] || fail "compiler-rt built nothing for $name"
ls -la "$OUT/resource/lib/$runtime" >&2

mkdir -p "$OUT/licenses/llvm"
cp "$src/llvm/LICENSE.TXT" "$OUT/licenses/llvm/LICENSE.TXT"
log "compiler-rt of $name in $OUT/resource/lib/$runtime"
