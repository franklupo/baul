#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# targets.sh [TARGET...]: the sysroot and the compiler-rt of every target of targets.toml (or of those
# named) in out/targets and out/resource. They are the same for every host: built once, packed in
# each host archive by recipes/host.sh.

source "$(dirname "$0")/lib.sh"

if [ $# -gt 0 ]; then
    names=("$@")
else
    mapfile -t names < <(toml_sections "$ROOT/targets.toml")
fi

for name in "${names[@]}"; do
    libc=$(target "$name" libc)
    [ -n "$libc" ] || fail "no target $name in targets.toml"
    log "target $name ($libc)"
    bash "$ROOT/recipes/$libc.sh" "$name"
    bash "$ROOT/recipes/compiler-rt.sh" "$name"
done
