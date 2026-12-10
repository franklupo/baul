#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# libsystem.py CLANG TRIPLE INCLUDE STUBS OUT VERSION: writes OUT, the libSystem.tbd of a macOS sysroot.
#
# The symbols are those the open headers of INCLUDE declare: every header is parsed by CLANG for TRIPLE
# (clang -ast-dump=json), and every function and extern variable with external linkage is kept, under
# the name the linker sees (clang's mangled name: a leading underscore, or the __asm label, as
# `_stat$INODE64`). STUBS, the libSystem.s of macos-minimal-sdk, adds what no header declares
# (compiler-rt builtins, internals). The names of libsystem-exclude.txt, which libSystem does not
# export, are left out.
# A .tbd holds names only: the linker writes them as imports of /usr/lib/libSystem.B.dylib, and on the
# Mac dyld finds each one in libSystem or in a library it re-exports.

import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

clang, triple, include, stubs, out, version = sys.argv[1:7]


def headers():
    for root, _, files in os.walk(include):
        for name in files:
            if name.endswith(".h"):
                yield os.path.relpath(os.path.join(root, name), include).replace(os.sep, "/")


def symbols_of(header):
    """The linker names of what HEADER declares, or None when it does not compile on its own."""
    command = [clang, "--no-default-config", "--target=" + triple, "-nostdlibinc", "-isystem", include,
               "-fsyntax-only", "-Xclang", "-ast-dump=json", "-x", "c", "-"]
    result = subprocess.run(command, input=f"#include <{header}>\n", capture_output=True, text=True)
    if result.returncode != 0:
        return None
    found = set()
    for decl in json.loads(result.stdout).get("inner", []):
        kind = decl.get("kind")
        if kind not in ("FunctionDecl", "VarDecl") or decl.get("isImplicit"):
            continue
        if decl.get("storageClass") == "static" or decl.get("inline"):
            continue
        if kind == "VarDecl" and decl.get("storageClass") != "extern":
            continue
        attrs = {a.get("kind") for a in decl.get("inner", []) if isinstance(a, dict)}
        if "UnavailableAttr" in attrs:
            continue
        # mangledName is the name the linker sees, Darwin's underscore included; an __asm label is
        # marked by \x01 and is final as written.
        name = decl.get("mangledName")
        if not name:
            continue
        found.add(name[1:] if name.startswith("\x01") else name)
    return found


with ThreadPoolExecutor(max_workers=os.cpu_count()) as pool:
    results = dict(zip(sorted(headers()), pool.map(symbols_of, sorted(headers()))))

symbols = set()
for found in results.values():
    symbols |= found or set()
from_headers = len(symbols)
with open(stubs, encoding="utf-8") as f:
    symbols |= set(re.findall(r"^\.globa?l\s+(\S+)", f.read(), re.M))
# Names libSystem does not export (recipes/libsystem-exclude.txt): a program would link, then fail to start.
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "libsystem-exclude.txt"), encoding="utf-8") as f:
    excluded = {line.strip() for line in f if line.strip() and not line.startswith("#")}
symbols -= excluded

skipped = sorted(h for h, found in results.items() if found is None)
print(f"libSystem.tbd: {len(symbols)} symbols, {from_headers} from {len(results) - len(skipped)} headers, "
      f"{len(skipped)} headers that do not compile alone", file=sys.stderr)

arch = triple.split("-")[0]
with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write("--- !tapi-tbd\n")
    f.write("tbd-version:     4\n")
    f.write(f"targets:         [ {arch}-macos ]\n")
    f.write("install-name:    '/usr/lib/libSystem.B.dylib'\n")
    f.write(f"current-version: {version}\n")
    f.write("exports:\n")
    f.write(f"  - targets:         [ {arch}-macos ]\n")
    f.write("    symbols:         [ ")
    f.write(",\n                       ".join(f"'{s}'" for s in sorted(symbols)))
    f.write(" ]\n...\n")
