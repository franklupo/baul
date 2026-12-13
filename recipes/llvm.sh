#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# llvm.sh: clang, lld and dsymutil built from the pinned LLVM source for the Linux x64 host, in
# out/llvm, and archived as out/llvm-<version>-linux-x64-<mode>.tar.xz. The experiment of a clang of
# baul's own: only options of the build, never a patch to LLVM. One program, llvm, holds every tool
# (LLVM_TOOL_LLVM_DRIVER_BUILD), with the backends of baul's targets only. BAUL_LLVM is the mode:
#   none  a plain build (the default);
#   thin  with ThinLTO;
#   pgo   with ThinLTO and the profile of a training run, as LLVM builds its releases
#         (clang/cmake/caches/Release.cmake): an instrumented clang compiles SQLite's amalgamation
#         for every backend, at -O0 and -O2, and links it, and what it counted builds the last one.

source "$(dirname "$0")/lib.sh"

mode=${BAUL_LLVM:-none}
case $mode in
    none | thin | pgo) ;;
    *) fail "BAUL_LLVM is none, thin or pgo, not $mode" ;;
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
        --exclude="$top/bolt" --exclude="$top/openmp" --exclude="$top/libcxx" \
        --exclude="$top/clang-tools-extra" --exclude="$top/compiler-rt" \
        --exclude="$top/llvm/test" --exclude="$top/clang/test" --exclude="$top/lld/test" \
        --exclude="$top/llvm/unittests" --exclude="$top/clang/unittests" --exclude="$top/lld/unittests"
fi

# configure BUILD INSTALL [OPTION...]: the CMake of clang, lld and dsymutil in BUILD, to install in INSTALL.
configure() {
    local build=$1 install=$2
    shift 2
    rm -rf "$build" "$install"
    cmake -G Ninja -S "$src/llvm" -B "$build" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="$install" \
        -DCMAKE_C_COMPILER="$llvm/bin/clang" -DCMAKE_CXX_COMPILER="$llvm/bin/clang++" \
        -DCMAKE_AR="$llvm/bin/llvm-ar" -DCMAKE_RANLIB="$llvm/bin/llvm-ranlib" \
        -DLLVM_USE_LINKER=lld \
        -DLLVM_ENABLE_PROJECTS="clang;lld" \
        -DLLVM_TARGETS_TO_BUILD="X86;AArch64;ARM;WebAssembly" \
        -DLLVM_ENABLE_ASSERTIONS=OFF \
        -DLLVM_APPEND_VC_REV=OFF \
        -DLLVM_TOOL_LLVM_DRIVER_BUILD=ON \
        -DLLVM_DISTRIBUTION_COMPONENTS="llvm-driver;clang;lld;dsymutil;clang-resource-headers" \
        -DLLVM_PARALLEL_LINK_JOBS=1 \
        -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_DOCS=OFF \
        -DCLANG_INCLUDE_TESTS=OFF -DCLANG_INCLUDE_DOCS=OFF -DCLANG_ENABLE_STATIC_ANALYZER=OFF \
        -DCLANG_PLUGIN_SUPPORT=OFF -DCLANG_ENABLE_ARCMT=OFF -DCLANG_ENABLE_OBJC_REWRITER=OFF \
        -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_LIBEDIT=OFF \
        -DLLVM_ENABLE_LIBPFM=OFF -DLLVM_ENABLE_BINDINGS=OFF \
        "$@"
}

# train CLANG PROFILE: runs the instrumented clang at CLANG on SQLite's amalgamation and merges what
# it counted into PROFILE. Every backend compiles it at -O0 and -O2; the ELF ones link it too, as a
# shared library, for lld. A run that fails (a target the preprocessed text does not suit) is told
# and skipped: the others still count.
train() {
    local clang=$1 profile=$2 work=$WORK/train
    rm -rf "$work"
    mkdir -p "$work/raw"
    unzip -q -j -o "$(fetch "$(version bench sqlite_url)" "$(version bench sqlite_sha256)")" '*/sqlite3.c' -d "$work"
    "$llvm/bin/clang" -E -P "$work/sqlite3.c" -o "$work/sqlite.i"
    export LLVM_PROFILE_FILE=$work/raw/%m-%p.profraw
    local triple opt
    # s390x-unknown-linux-gnu (disabled: SystemZ backend is not built)
    for triple in x86_64-unknown-linux-gnu aarch64-unknown-linux-gnu armv7-unknown-linux-gnueabihf \
        x86_64-w64-windows-gnu arm64-apple-macos wasm32-unknown-wasip1; do
        # The ELF objects are linked as a shared library: position independent.
        local pic=
        case $triple in *linux*) pic=-fPIC ;; esac
        for opt in -O0 -O2; do
            if "$clang" --no-default-config --target=$triple -c $opt $pic -w -x c "$work/sqlite.i" -o "$work/s.o"; then
                case $triple in
                    *linux*) "$clang" --no-default-config --target=$triple -fuse-ld=lld -shared -nostdlib \
                        "$work/s.o" -o "$work/s.so" || log "train: no link for $triple" ;;
                esac
            else
                log "train: $triple $opt did not compile"
            fi
        done
    done
    "$clang" --no-default-config -E -dM -x c "$work/sqlite3.c" > /dev/null
    "$clang" --no-default-config -fsyntax-only -Xclang -ast-dump=json -w -x c "$work/sqlite.i" > /dev/null
    unset LLVM_PROFILE_FILE
    "$llvm/bin/llvm-profdata" merge -output="$profile" "$work"/raw/*.profraw
    log "trained: $(ls "$work"/raw | wc -l) profiles"
}

start=$SECONDS
gc_flags=(
    -DCMAKE_C_FLAGS="-ffunction-sections -fdata-sections"
    -DCMAKE_CXX_FLAGS="-ffunction-sections -fdata-sections"
    -DCMAKE_EXE_LINKER_FLAGS="-Wl,--gc-sections"
)
case $mode in
    none) configure "$WORK/build/llvm" "$OUT/llvm" "${gc_flags[@]}" ;;
    thin) configure "$WORK/build/llvm" "$OUT/llvm" -DLLVM_ENABLE_LTO=Thin "${gc_flags[@]}" ;;
    pgo)
        # The profile runtime the instrumented clang links: the builder leaves the .a files of its lib out.
        extract "$(llvm_archive linux-x64)" "$llvm" "lib/clang/$LLVM_MAJOR/lib/*/libclang_rt.profile*"
        configure "$WORK/build/llvm-instrumented" "$WORK/llvm-instrumented" -DLLVM_BUILD_INSTRUMENTED=IR
        ninja -C "$WORK/build/llvm-instrumented" install-distribution
        log "instrumented in $(( (SECONDS - start) / 60 )) min"
        train "$WORK/llvm-instrumented/bin/clang" "$WORK/clang.profdata"
        log "trained in $(( (SECONDS - start) / 60 )) min"
        pgo_warn="-Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date"
        configure "$WORK/build/llvm" "$OUT/llvm" -DLLVM_ENABLE_LTO=Thin \
            -DLLVM_PROFDATA_FILE="$WORK/clang.profdata" \
            -DCMAKE_C_FLAGS="-ffunction-sections -fdata-sections $pgo_warn" \
            -DCMAKE_CXX_FLAGS="-ffunction-sections -fdata-sections $pgo_warn" \
            -DCMAKE_EXE_LINKER_FLAGS="-Wl,--gc-sections"
        ;;
esac
ninja -C "$WORK/build/llvm" install-distribution-stripped
log "built in $(( (SECONDS - start) / 60 )) min"

archive=$OUT/llvm-$LLVM_VERSION-linux-x64-$mode.tar.xz
tar -C "$OUT" -cf - llvm | xz -T0 -9 > "$archive"
log "$archive: $(du -h "$archive" | cut -f1)"
