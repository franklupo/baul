#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# llvm.sh: clang, lld and dsymutil built from the pinned LLVM source for the Linux x64 host, in
# out/llvm, and archived as out/llvm-<version>-linux-x64-<lto>.tar.xz. The experiment of a clang of
# baul's own: only options of the build, never a patch to LLVM. One program, llvm, holds every tool
# (LLVM_TOOL_LLVM_DRIVER_BUILD), with the backends of baul's targets only. BAUL_LTO=thin builds it
# with ThinLTO; the default is none.

source "$(dirname "$0")/lib.sh"

lto=${BAUL_LTO:-none}
case $lto in
    none) lto_flag=OFF ;;
    thin) lto_flag=Thin ;;
    *) fail "BAUL_LTO is none or thin, not $lto" ;;
esac

llvm=$(builder)
src=$WORK/src/llvm-full-$LLVM_VERSION
if [ ! -f "$src/llvm/CMakeLists.txt" ]; then
    log "unpack the LLVM source"
    rm -rf "$src"
    mkdir -p "$src"
    top=llvm-project-$LLVM_VERSION.src
    tar -x -f "$(fetch "$(version llvm source_url)" "$(version llvm source_sha256)")" -C "$src" \
        --strip-components=1 \
        --exclude="$top/flang" --exclude="$top/mlir" --exclude="$top/lldb" --exclude="$top/polly" \
        --exclude="$top/bolt" --exclude="$top/openmp" --exclude="$top/libcxx" --exclude="$top/libc" \
        --exclude="$top/clang-tools-extra" --exclude="$top/compiler-rt" \
        --exclude="$top/llvm/test" --exclude="$top/clang/test" --exclude="$top/lld/test" \
        --exclude="$top/llvm/unittests" --exclude="$top/clang/unittests" --exclude="$top/lld/unittests"
fi

build=$WORK/build/llvm-$lto
install=$OUT/llvm
rm -rf "$build" "$install"
cmake -G Ninja -S "$src/llvm" -B "$build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$install" \
    -DCMAKE_C_COMPILER="$llvm/bin/clang" -DCMAKE_CXX_COMPILER="$llvm/bin/clang++" \
    -DCMAKE_AR="$llvm/bin/llvm-ar" -DCMAKE_RANLIB="$llvm/bin/llvm-ranlib" \
    -DLLVM_USE_LINKER=lld \
    -DLLVM_ENABLE_PROJECTS="clang;lld" \
    -DLLVM_TARGETS_TO_BUILD="X86;AArch64;ARM;SystemZ;WebAssembly" \
    -DLLVM_ENABLE_ASSERTIONS=OFF \
    -DLLVM_TOOL_LLVM_DRIVER_BUILD=ON \
    -DLLVM_DISTRIBUTION_COMPONENTS="llvm-driver;clang;lld;dsymutil;clang-resource-headers" \
    -DLLVM_ENABLE_LTO="$lto_flag" \
    -DLLVM_PARALLEL_LINK_JOBS=1 \
    -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_DOCS=OFF \
    -DCLANG_INCLUDE_TESTS=OFF -DCLANG_INCLUDE_DOCS=OFF -DCLANG_ENABLE_STATIC_ANALYZER=OFF \
    -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_LIBEDIT=OFF \
    -DLLVM_ENABLE_LIBPFM=OFF -DLLVM_ENABLE_BINDINGS=OFF
start=$SECONDS
ninja -C "$build" install-distribution-stripped
log "built in $(( (SECONDS - start) / 60 )) min"

archive=$OUT/llvm-$LLVM_VERSION-linux-x64-$lto.tar.xz
tar -C "$OUT" -cf - llvm | xz -T0 -9 > "$archive"
log "$archive: $(du -h "$archive" | cut -f1)"
