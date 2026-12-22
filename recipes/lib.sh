# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# What every recipe shares: the folders, reading the toml files, downloads checked against their hash,
# and the clang that builds the targets (the Linux x64 one of the pinned LLVM release).

set -euo pipefail
shopt -s inherit_errexit

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=${BAUL_WORK:-$ROOT/work}
OUT=${BAUL_OUT:-$ROOT/out}
DOWNLOADS=$WORK/downloads
mkdir -p "$WORK" "$OUT" "$DOWNLOADS"

# toml_get FILE SECTION KEY: the string value of KEY in [SECTION]; empty when there is none.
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

# toml_sections FILE: the names of the top level sections of FILE, in order.
toml_sections() {
    awk '/^\[[^.]*\]$/ { name = $0; gsub(/[\[\]]/, "", name); print name }' "$1"
}

version() { toml_get "$ROOT/versions.toml" "$1" "$2"; }
target() { toml_get "$ROOT/targets.toml" "$1" "$2"; }

LLVM_VERSION=$(version llvm version)
LLVM_MAJOR=$(version llvm major)
# The version of baul is the day of its build, YYYYMMDD (.N for the Nth of a day): the CI sets it
# (.github/workflows/build.yml), a local build is "dev".
BAUL_VERSION=${BAUL_VERSION:-dev}

log() { printf '== %s\n' "$*" >&2; }
# fail MESSAGE: stops the recipe. In a command substitution, as in extract "$(fetch ...)", exit ends only
# the subshell, and the command would go on with an empty value: the signal stops the recipe itself.
trap 'exit 1' USR1
fail() {
    printf 'error: %s\n' "$*" >&2
    [ "$BASHPID" = "$$" ] || kill -s USR1 "$$"
    exit 1
}

# fetch URL SHA256 [NAME]: the path of the download (NAME, or the last part of URL), fetched once and
# checked every time.
fetch() {
    local url=$1 sha=$2 file
    file=$DOWNLOADS/${3:-$(basename "${url%%\?*}")}
    if [ ! -f "$file" ]; then
        log "download $url"
        curl -fsSL --retry 3 --retry-all-errors -o "$file.part" "$url" || fail "download of $url"
        mv "$file.part" "$file"
    fi
    echo "$sha  $file" | sha256sum -c --quiet - >&2 || { rm -f "$file"; fail "hash of $file"; }
    echo "$file"
}

# llvm_archive HOST: the downloaded LLVM release of HOST.
llvm_archive() {
    fetch "$(version "host.$1" url)" "$(version "host.$1" sha256)"
}

# extract ARCHIVE DEST [PATTERN...]: unpacks ARCHIVE into DEST without its top folder, only PATTERN when given.
extract() {
    local archive=$1 dest=$2
    shift 2
    mkdir -p "$dest"
    local flags=(-x -f "$archive" -C "$dest" --strip-components=1)
    case $archive in
        # LLVM's releases use a 1 GiB zstd window: decoding it needs --long=31.
        *.zst) flags+=(--use-compress-program="zstd -d --long=31") ;;
    esac
    if [ $# -gt 0 ]; then
        flags+=(--wildcards --no-anchored "$@")
    fi
    tar "${flags[@]}"
}

# builder [HOST]: the folder of the LLVM release of HOST (default linux-x64, the one that builds the
# targets): clang, lld, llvm-ar, llvm-ranlib, llvm-profdata. Its libc++ headers are left out: on macOS
# clang then takes those of the SDK, which match the system's libc++.
builder() {
    local host=${1:-linux-x64} dir=$WORK/builder
    [ "$host" = linux-x64 ] || dir=$WORK/builder-$host
    if [ ! -x "$dir/bin/clang" ]; then
        log "unpack the builder LLVM of $host"
        rm -rf "$dir"
        extract "$(llvm_archive "$host")" "$dir" \
            --exclude='*/include/llvm*' --exclude='*/include/clang*' --exclude='*/include/mlir*' \
            --exclude='*/include/c++*' --exclude='*/lib/*.a' --exclude='*/share/*' --exclude='*/libexec/*'
    fi
    echo "$dir"
}
