#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# release.sh TAG DIST: publishes the GitHub release TAG with the archives of DIST and their sha256.
# TAG must be the version of versions.toml, so an archive always says what it is.

source "$(dirname "$0")/lib.sh"

tag=$1
dist=$2
[ "$tag" = "$BAUL_VERSION" ] || fail "tag $tag is not the version of versions.toml ($BAUL_VERSION)"
ls "$dist"/baul-"$tag"-*.tar.xz > /dev/null || fail "no archive of $tag in $dist"

notes=$WORK/notes.md
{
    echo "baul $tag: clang and lld $LLVM_VERSION with a sysroot for every target, one archive per host."
    echo
    echo "| Input | Version |"
    echo "|---|---|"
    echo "| LLVM | $LLVM_VERSION |"
    echo "| musl | $(version musl version) and the upstream fixes of versions.toml |"
    echo "| llvm-mingw (mingw-w64) | $(version llvm-mingw version) |"
    echo "| macos-minimal-sdk | $(version macos-minimal-sdk version) |"
    echo
    echo "Targets: $(toml_sections "$ROOT/targets.toml" | paste -sd ' ')"
    echo
    echo '```'
    cat "$dist"/*.sha256
    echo '```'
} > "$notes"

gh release create "$tag" "$dist"/baul-"$tag"-* --title "baul $tag" --notes-file "$notes" --verify-tag
