#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# release.sh DIST: publishes the GitHub release BAUL_VERSION (the day, set by the CI) with the
# archives of DIST and their sha256, and its tag on the commit that was tested (GITHUB_SHA).

source "$(dirname "$0")/lib.sh"

tag=$BAUL_VERSION
dist=$1
[ "$tag" != dev ] || fail "no BAUL_VERSION: releases come from the CI"
ls "$dist"/baul-"$tag"-*.tar.xz > /dev/null || fail "no archive of $tag in $dist"

notes=$WORK/notes.md
{
    echo "baul $tag: clang and lld $LLVM_VERSION with a sysroot for every target, one archive per host."
    echo
    echo "Built from $GITHUB_SHA."
    echo
    echo "| Input | Version |"
    echo "|---|---|"
    echo "| LLVM | $LLVM_VERSION |"
    echo "| musl | $(version musl version) and the upstream fixes of versions.toml |"
    echo "| llvm-mingw (mingw-w64) | $(version llvm-mingw version) |"
    echo "| macOS headers (apple-oss-distributions) | $(version apple macos) |"
    echo "| wasi-sdk (wasi-libc) | $(version wasi-sdk version) |"
    echo
    echo "Targets: $(toml_sections "$ROOT/targets.toml" | paste -sd ' ')"
    echo
    echo '```'
    cat "$dist"/*.sha256
    echo '```'
} > "$notes"

gh release create "$tag" "$dist"/baul-"$tag"-* --title "baul $tag" --notes-file "$notes" \
    --target "${GITHUB_SHA:?}"
