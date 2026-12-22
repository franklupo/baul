#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# host.sh HOST: the archive of baul for HOST in out/dist/baul-<version>-<HOST>.tar.xz. It takes clang,
# lld, dsymutil, llvm-ar and llvm-rc, the clang baul built (recipes/llvm.sh: one program, llvm, every
# tool a name of it), and clang's own headers, then adds what recipes/targets.sh built (out/targets,
# out/resource, out/licenses) and one config file per target. A Linux machine packs the archive of
# every host: the only thing compiled here is the launcher of llvm.exe for a Windows host
# (recipes/launcher.c).
# The clang is own_url of versions.toml, or BAUL_OWN_LLVM, the path of an archive of recipes/llvm.sh.
# With BAUL_CLANG=official it is the one of the LLVM release, and the archive is
# baul-<version>-<HOST>-official.

source "$(dirname "$0")/lib.sh"

host=$1
exe=$(version "host.$host" exe)
[ -n "$(version "host.$host" url)" ] || fail "no host $host in versions.toml"
[ -d "$OUT/targets" ] || fail "no targets in $OUT/targets: run recipes/targets.sh first"

case ${BAUL_CLANG:-own} in
    own) own=${BAUL_OWN_LLVM:-$(fetch "$(version "host.$host" own_url)" "$(version "host.$host" own_sha256)")} ;;
    official) own= ;;
    *) fail "BAUL_CLANG is own or official, not $BAUL_CLANG" ;;
esac
if [ -n "$own" ]; then
    src=$WORK/host/$host-own
    rm -rf "$src"
    extract "$own" "$src"
    # The license of LLVM, from the source the clang was built from.
    extract "$(fetch "$(version llvm source_url)" "$(version llvm source_sha256)")" "$WORK/llvm-license" \
        "llvm-project-$LLVM_VERSION.src/llvm/LICENSE.TXT"
    cp "$WORK/llvm-license/llvm/LICENSE.TXT" "$src/LICENSE.TXT"
else
    src=$WORK/host/$host
fi
if [ -z "$own" ] && [ ! -x "$src/bin/clang$exe" ]; then
    rm -rf "$src"
    archive=$(llvm_archive "$host")
    # Each release names its files its own way (clang-23 next to clang on Linux and macOS only): list
    # the archive, keep what is there.
    tar -t --use-compress-program="zstd -d --long=31" -f "$archive" \
        | grep -E "^[^/]+/(bin/(clang|clang-[0-9]+|lld|ld\.lld|ld64\.lld|lld-link|wasm-ld|llvm-ar|llvm-rc)($exe)?|lib/clang/$LLVM_MAJOR/include/.*[^/]|LICENSE\.TXT)$" \
        > "$WORK/host-$host.list"
    mkdir -p "$src"
    tar -x --use-compress-program="zstd -d --long=31" -f "$archive" -C "$src" --strip-components=1 \
        -T "$WORK/host-$host.list"
fi

name=baul-$BAUL_VERSION-$host
[ -n "$own" ] || name=$name-official
pkg=$OUT/pkg/$name
rm -rf "$pkg"
mkdir -p "$pkg/bin" "$pkg/lib/clang/$LLVM_MAJOR/lib"

# clang and lld. lld picks its flavor from the name it runs as: every name clang calls (ld.lld,
# ld64.lld, lld-link, wasm-ld) must be there. On Linux and macOS they are symbolic links to lld; on Windows,
# where the release has a copy of 73 MB for each, they are hard links to one file: the archive and
# the disk hold it once (GNU tar, bsdtar and .NET's TarFile extract hard links).
# The clang of baul is one program, llvm: clang, clang-<major>, the names of lld and dsymutil are
# symbolic links to it on Linux and macOS, and on Windows copies of recipes/launcher.c, which runs
# llvm.exe (made below, once the sysroots are in the package).
# llvm-ar packs .o files into a static library, also as ar, ranlib and llvm-ranlib; llvm-rc compiles a
# Windows .rc into a .res, also as llvm-windres. Their names are made only where the clang has the
# tool (bin/llvm-ar, bin/llvm-rc): llvm-23.1.5.1 has neither, llvm-23.1.5.2 has both.
multi=
[ -n "$own" ] && [ -e "$src/bin/llvm$exe" ] && multi=1
names=(clang "clang-$LLVM_MAJOR" ld.lld ld64.lld lld-link wasm-ld dsymutil)
aliases=(ar:llvm-ar ranlib:llvm-ar llvm-ranlib:llvm-ar llvm-windres:llvm-rc)
for tool in llvm-ar llvm-rc; do [ ! -e "$src/bin/$tool$exe" ] || names+=("$tool"); done
for pair in "${aliases[@]}"; do [ ! -e "$src/bin/${pair#*:}$exe" ] || names+=("${pair%%:*}"); done
if [ -n "$multi" ]; then
    cp "$src/bin/llvm$exe" "$pkg/bin/llvm$exe"
    [ -n "$exe" ] || for tool in "${names[@]}"; do ln -s llvm "$pkg/bin/$tool"; done
else
    if [ -n "$own" ]; then
        for tool in clang lld dsymutil; do cp "$src/bin/$tool$exe" "$pkg/bin/"; done
        for tool in llvm-ar llvm-rc; do [ ! -e "$src/bin/$tool$exe" ] || cp "$src/bin/$tool$exe" "$pkg/bin/"; done
    else
        cp -a "$src/bin/." "$pkg/bin/"
    fi
    [ -e "$pkg/bin/lld$exe" ] || fail "no lld$exe in the LLVM of $host"
    for tool in ld.lld ld64.lld lld-link wasm-ld; do
        rm -f "$pkg/bin/$tool$exe"
        if [ -n "$exe" ]; then
            ln "$pkg/bin/lld$exe" "$pkg/bin/$tool$exe"
        else
            ln -s lld "$pkg/bin/$tool"
        fi
    done
    # On Windows lld.exe itself is called by no one: only its other names stay.
    [ -z "$exe" ] || rm "$pkg/bin/lld$exe"
    # The other names of llvm-ar and llvm-rc, as those of lld.
    for pair in "${aliases[@]}"; do
        tool=${pair%%:*} to=${pair#*:}
        [ -e "$pkg/bin/$to$exe" ] || continue
        rm -f "$pkg/bin/$tool$exe"
        if [ -n "$exe" ]; then
            ln "$pkg/bin/$to$exe" "$pkg/bin/$tool$exe"
        else
            ln -s "$to" "$pkg/bin/$tool"
        fi
    done
fi
[ -e "$pkg/bin/clang$exe" ] || [ -n "$multi" ] || fail "no clang$exe in the LLVM release of $host"

cp -a "$src/lib/clang/$LLVM_MAJOR/include" "$pkg/lib/clang/$LLVM_MAJOR/include"
cp -a "$OUT/resource/lib/." "$pkg/lib/clang/$LLVM_MAJOR/lib/"
mkdir -p "$pkg/targets"
cp -a "$OUT/licenses" "$pkg/licenses"
mkdir -p "$pkg/licenses/llvm" "$pkg/licenses/baul"
[ -f "$src/LICENSE.TXT" ] && cp "$src/LICENSE.TXT" "$pkg/licenses/llvm/LICENSE.TXT"
cp "$ROOT/LICENSE" "$pkg/licenses/baul/LICENSE"
# The targets.toml of the archive: the targets this host's clang builds for, without not_on.
awk -v host="$host" '
    function flush() { if (block != "" && !skip) printf "%s", block; block = ""; skip = 0 }
    /^\[/ { flush() }
    /^not_on *=/ { if ((" " $0 " ") ~ (" \"?" host "[\" ]")) skip = 1; next }
    { block = block $0 "\n" }
    END { flush() }' "$ROOT/targets.toml" > "$pkg/targets.toml"

# One config file per target, next to clang: `clang --target=<triple>` reads bin/<triple>.cfg.
while IFS= read -r target_name; do
    cp -a "$OUT/targets/$target_name" "$pkg/targets/$target_name"
    triple=$(target "$target_name" triple)
    libc=$(target "$target_name" libc)
    sed -e "s|@NAME@|$target_name|g" -e "s|@MIN@|$(target "$target_name" min)|g" \
        "$ROOT/cfg/$libc.cfg" > "$pkg/bin/$triple.cfg"
    # Some clang builds look the file up by the triple as clang normalizes it (x86_64-w64-mingw32
    # becomes x86_64-w64-windows-gnu): the same file under that name too.
    runtime=$(target "$target_name" runtime)
    case $runtime in
        "$triple" | darwin) ;;
        *) cp "$pkg/bin/$triple.cfg" "$pkg/bin/$runtime.cfg" ;;
    esac
done < <(toml_sections "$pkg/targets.toml")

# The launcher of llvm.exe, built for this Windows host by the builder clang with the package's own
# config file, sysroot and compiler-rt, then copied under each name.
if [ -n "$multi" ] && [ -n "$exe" ]; then
    triple=$(target "$host" triple)
    "$(builder)/bin/clang" --target="$triple" --config="$pkg/bin/$triple.cfg" -resource-dir "$pkg/lib/clang/$LLVM_MAJOR" \
        -Os -municode -s -Wl,--no-insert-timestamp "$ROOT/recipes/launcher.c" -o "$WORK/launcher-$host.exe"
    for tool in "${names[@]}"; do cp "$WORK/launcher-$host.exe" "$pkg/bin/$tool$exe"; done
fi

# A file the same in more targets (the headers of mingw-w64 and of macOS, one for each architecture)
# is kept once: the others are hard links to it, as the names of lld are.
find "$pkg/targets" -type f -print0 | xargs -0 sha256sum | sort |
    awk '{ file = substr($0, 67) } $1 == hash { print first "\t" file; next } { hash = $1; first = file }' |
    while IFS=$'\t' read -r first file; do ln -f "$first" "$file"; done

{
    echo "baul $BAUL_VERSION"
    echo "llvm $LLVM_VERSION${own:+ (built by baul)}"
    echo "musl $(version musl version)"
    echo "llvm-mingw $(version llvm-mingw version)"
    echo "macos headers $(version apple macos) (apple-oss-distributions)"
    echo "wasi-sdk $(version wasi-sdk version)"
} > "$pkg/VERSION"

mkdir -p "$OUT/dist"
tar -C "$OUT/pkg" -cf - "$name" | xz -T0 -9 > "$OUT/dist/$name.tar.xz"
(cd "$OUT/dist" && sha256sum "$name.tar.xz" > "$name.tar.xz.sha256")
log "$(du -sh "$pkg" | cut -f1) unpacked, $(du -h "$OUT/dist/$name.tar.xz" | cut -f1) packed: $OUT/dist/$name.tar.xz"
