#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# darwin.sh TARGET: the macOS sysroot of TARGET in out/targets/TARGET/usr. The headers come from
# macos-minimal-sdk, which took them from Apple's open source releases (APSL 2.0 and BSD licenses);
# libSystem is a stub linked here from its list of symbols: the linker reads its names, the program
# finds the real library on the Mac.

source "$(dirname "$0")/lib.sh"

name=$1
triple=$(target "$name" triple)
arch=$(target "$name" arch)
min=$(target "$name" min)
[ "$(target "$name" libc)" = darwin ] || fail "$name is not a darwin target"

llvm=$(builder)
src=$WORK/src/macos-minimal-sdk
if [ ! -d "$src/src/usr/include" ]; then
    rm -rf "$src"
    extract "$(fetch "$(version macos-minimal-sdk url)" "$(version macos-minimal-sdk sha256)")" "$src"
fi

dest=$OUT/targets/$name
rm -rf "$dest"
mkdir -p "$dest/usr/lib"
cp -rL "$src/src/usr/include" "$dest/usr/include"
"$llvm/bin/clang" --no-default-config --target="$triple$min" -dynamiclib -fuse-ld=lld -nostdlib \
    -Wl,-install_name,/usr/lib/libSystem.B.dylib \
    -Wl,-compatibility_version,1.0.0 \
    -Wl,-current_version,"$(version macos-minimal-sdk libsystem_version)" \
    -o "$dest/usr/lib/libSystem.dylib" "$src/src/$arch/libSystem.s"

mkdir -p "$OUT/licenses/macos-minimal-sdk"
sed -n '/^## License/,/^## More information/p' "$src/README.markdown" | sed '$d' > "$OUT/licenses/macos-minimal-sdk/LICENSE.md"
cat > "$OUT/licenses/macos-minimal-sdk/NOTICE" <<'EOF'
The macOS headers in targets/macos-*/usr/include come from macos-minimal-sdk
(https://github.com/tinygo-org/macos-minimal-sdk), which extracted them from Apple's open source
releases (https://opensource.apple.com): Libc, xnu, cctools, libpthread, libdispatch and Libm.
They are covered by the Apple Public Source License 2.0 (https://opensource.apple.com/apsl/) and by
BSD style licenses, as each file states. The few files that said only "all rights reserved" were
replaced by macos-minimal-sdk with public domain versions.

targets/macos-*/usr/lib/libSystem.dylib is a stub built by baul from the list of libSystem symbols of
macos-minimal-sdk: it holds names only, no code of Apple.
EOF
log "darwin sysroot of $name in $dest"
