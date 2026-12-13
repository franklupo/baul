#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# llvm.sh [HOST]: clang, lld and dsymutil built from the pinned LLVM source for HOST (default
# linux-x64), in out/llvm, and archived as out/llvm-<version>-<HOST>-<mode>.tar.xz. The clang of
# baul's own: only options of the build, never a patch to LLVM. One program, llvm, holds every tool
# (LLVM_TOOL_LLVM_DRIVER_BUILD; not on Windows, see below), with the backends of baul's targets
# only. Where it runs:
#   linux-x64, linux-arm64  on a Linux of that machine, built by the clang of its LLVM release;
#   macos-arm64             on a Mac with Xcode's SDK, built by the clang of its LLVM release, linked
#                           by ld64.lld (Apple's ld cannot read the bitcode of ThinLTO);
#   windows-x64, -arm64     on Linux x64, built by llvm-mingw's clang: no MSVC, libc++ linked
#                           statically, so llvm.exe needs only the Windows UCRT.
# BAUL_LLVM is the mode:
#   none  a plain build (the default);
#   thin  with ThinLTO;
#   pgo   with ThinLTO and the profile of a training run, as LLVM builds its releases
#         (clang/cmake/caches/Release.cmake): an instrumented clang compiles SQLite's amalgamation
#         for every backend, at -O0 and -O2, and links it, and what it counted builds the last one.
#         The training runs on linux-x64 only, and leaves the profile in
#         out/clang-<version>.profdata; every other host takes it from BAUL_PROFILE.

source "$(dirname "$0")/lib.sh"

host=${1:-linux-x64}
mode=${BAUL_LLVM:-none}
case $mode in
    none | thin | pgo) ;;
    *) fail "BAUL_LLVM is none, thin or pgo, not $mode" ;;
esac
profile=${BAUL_PROFILE:-}
[ "$mode" != pgo ] || [ "$host" = linux-x64 ] || [ -f "$profile" ] ||
    fail "pgo for $host needs BAUL_PROFILE, the profile of a pgo build for linux-x64"

# The compilers of the build, and what each host adds to it: gc is how the linker drops the sections
# nothing uses.
host_flags=()
case $host in
    linux-x64 | linux-arm64)
        llvm=$(builder "$host")
        cc=$llvm/bin/clang cxx=$llvm/bin/clang++ ar=$llvm/bin/llvm-ar ranlib=$llvm/bin/llvm-ranlib
        gc=-Wl,--gc-sections
        ;;
    macos-arm64)
        llvm=$(builder "$host")
        cc=$llvm/bin/clang cxx=$llvm/bin/clang++ ar=$llvm/bin/llvm-ar ranlib=$llvm/bin/llvm-ranlib
        SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
        export SDKROOT
        # LLVM makes its static libraries on Apple with libtool, and Xcode's cannot read the bitcode of
        # ThinLTO from a newer clang: the archives would have no symbol table for it.
        host_flags=(-DCMAKE_OSX_SYSROOT="$SDKROOT" -DCMAKE_OSX_ARCHITECTURES=arm64
            -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 -DCMAKE_LIBTOOL="$llvm/bin/llvm-libtool-darwin")
        gc=-Wl,-dead_strip
        ;;
    windows-x64 | windows-arm64)
        llvm=$(builder)
        mingw=$WORK/llvm-mingw-$(version llvm-mingw version)
        if [ ! -x "$mingw/bin/clang" ]; then
            log "unpack llvm-mingw"
            rm -rf "$mingw"
            extract "$(fetch "$(version llvm-mingw url)" "$(version llvm-mingw sha256)")" "$mingw"
        fi
        case $host in
            windows-x64) arch=x86_64 processor=AMD64 ;;
            windows-arm64) arch=aarch64 processor=ARM64 ;;
        esac
        cc=$mingw/bin/$arch-w64-mingw32-clang cxx=$mingw/bin/$arch-w64-mingw32-clang++
        ar=$mingw/bin/llvm-ar ranlib=$mingw/bin/llvm-ranlib
        # The tools the build runs (llvm-tblgen, clang-tblgen) are built for Linux by the builder clang.
        # The default target is the one of the LLVM release for Windows. No one program here: clang
        # starts its cc1 as "<its own path> <its name> -cc1", and only where its path resolves to llvm
        # (a symbolic link) is that a command llvm knows; clang.exe as a hard link would start
        # "clang.exe clang.exe -cc1". So clang, lld and dsymutil, as the LLVM release has them.
        host_flags=(-DCMAKE_SYSTEM_NAME=Windows -DCMAKE_SYSTEM_PROCESSOR=$processor
            -DCMAKE_RC_COMPILER="$mingw/bin/$arch-w64-mingw32-windres"
            -DCMAKE_STRIP="$mingw/bin/llvm-strip"
            -DLLVM_HOST_TRIPLE=$arch-w64-windows-gnu
            -DLLVM_DEFAULT_TARGET_TRIPLE=$arch-pc-windows-msvc
            "-DCROSS_TOOLCHAIN_FLAGS_NATIVE=-DCMAKE_C_COMPILER=$llvm/bin/clang;-DCMAKE_CXX_COMPILER=$llvm/bin/clang++"
            -DLLVM_TOOL_LLVM_DRIVER_BUILD=OFF
            -DLLVM_DISTRIBUTION_COMPONENTS="clang;lld;dsymutil;clang-resource-headers")
        gc="-Wl,--gc-sections -static"
        ;;
    *) fail "no build of clang for $host" ;;
esac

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
        -DCMAKE_C_COMPILER="$cc" -DCMAKE_CXX_COMPILER="$cxx" -DCMAKE_AR="$ar" -DCMAKE_RANLIB="$ranlib" \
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
        "${host_flags[@]}" "$@"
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
flags="-ffunction-sections -fdata-sections"
case $mode in
    none) configure "$WORK/build/llvm" "$OUT/llvm" \
        -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" -DCMAKE_EXE_LINKER_FLAGS="$gc" ;;
    thin) configure "$WORK/build/llvm" "$OUT/llvm" -DLLVM_ENABLE_LTO=Thin \
        -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" -DCMAKE_EXE_LINKER_FLAGS="$gc" ;;
    pgo)
        if [ -z "$profile" ]; then
            # The profile runtime the instrumented clang links: the builder leaves the .a files of its lib out.
            extract "$(llvm_archive linux-x64)" "$llvm" "lib/clang/$LLVM_MAJOR/lib/*/libclang_rt.profile*"
            configure "$WORK/build/llvm-instrumented" "$WORK/llvm-instrumented" -DLLVM_BUILD_INSTRUMENTED=IR
            ninja -C "$WORK/build/llvm-instrumented" install-distribution
            log "instrumented in $(( (SECONDS - start) / 60 )) min"
            profile=$OUT/clang-$LLVM_VERSION.profdata
            train "$WORK/llvm-instrumented/bin/clang" "$profile"
            log "trained in $(( (SECONDS - start) / 60 )) min"
        fi
        # The profile is counted on Linux x64: what other hosts compile differently has no count, or
        # a count that does not match (backend-plugin, a warning for each such function).
        flags="$flags -Wno-profile-instr-unprofiled -Wno-profile-instr-out-of-date -Wno-backend-plugin"
        configure "$WORK/build/llvm" "$OUT/llvm" -DLLVM_ENABLE_LTO=Thin -DLLVM_PROFDATA_FILE="$profile" \
            -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" -DCMAKE_EXE_LINKER_FLAGS="$gc"
        ;;
esac
ninja -C "$WORK/build/llvm" install-distribution-stripped
# Stripping changes the program after ld64.lld signed it, and macOS on arm64 runs only signed ones.
[ "$host" != macos-arm64 ] || codesign --force --sign - "$OUT/llvm/bin/llvm"
log "built in $(( (SECONDS - start) / 60 )) min"

archive=$OUT/llvm-$LLVM_VERSION-$host-$mode.tar.xz
tar -C "$OUT" -cf - llvm | xz -T0 -9 > "$archive"
log "$archive: $(du -h "$archive" | cut -f1)"
