#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# musl.sh TARGET: the musl sysroot of TARGET in out/targets/TARGET/usr, static only, built with the
# builder clang. The layout (usr/include, usr/lib) is where clang's Linux driver looks under --sysroot.

source "$(dirname "$0")/lib.sh"

name=$1
triple=$(target "$name" triple)
[ "$(target "$name" libc)" = musl ] || fail "$name is not a musl target"

llvm=$(builder)
src=$WORK/src/musl-$(version musl version)
if [ ! -f "$src/configure" ]; then
    rm -rf "$src"
    extract "$(fetch "$(version musl url)" "$(version musl sha256)")" "$src"
    # The fixes musl published after the release, as upstream commits: each one fetched from
    # git.musl-libc.org and checked against its sha256 like every other input.
    for pin in $(version musl patches); do
        commit=${pin%%:*}
        log "apply musl commit $commit"
        patch -d "$src" -p1 --no-backup-if-mismatch \
            < "$(fetch "$(version musl patch_url)$commit" "${pin#*:}" "musl-$commit.patch")"
    done
fi

build=$WORK/build/musl-$name
dest=$OUT/targets/$name
rm -rf "$build" "$dest"
mkdir -p "$build"
(
    cd "$build"
    "$src/configure" --target="$triple" --prefix=/usr --disable-shared --disable-wrapper \
        CC="$llvm/bin/clang --target=$triple --no-default-config" \
        AR="$llvm/bin/llvm-ar" RANLIB="$llvm/bin/llvm-ranlib" \
        CFLAGS="-funwind-tables -fasynchronous-unwind-tables"
    make -j"$(nproc)"
    make install-libs install-headers DESTDIR="$dest"
)
mkdir -p "$OUT/licenses/musl"
cp "$src/COPYRIGHT" "$OUT/licenses/musl/COPYRIGHT"
log "musl sysroot of $name in $dest"
