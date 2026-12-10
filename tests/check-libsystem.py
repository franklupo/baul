#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# check-libsystem.py TBD: on a Mac, checks that every name of baul's libSystem.tbd is exported by the
# real libSystem, as the .tbd files of Xcode's SDK describe it (libSystem.B.tbd and the libraries it
# re-exports, usr/lib/system). A name that is not there links, then fails when the program starts.
# The SDK is only read here, on the runner: nothing of it goes into baul.

import glob
import os
import re
import subprocess
import sys

NAME = re.compile(r"(?<![\w$.])(_[A-Za-z0-9_$.]+)")


def names(path):
    with open(path, encoding="utf-8") as f:
        return set(NAME.findall(f.read()))


sdk = subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"], capture_output=True, text=True,
                     check=True).stdout.strip()
files = [os.path.join(sdk, "usr/lib/libSystem.B.tbd")] + glob.glob(os.path.join(sdk, "usr/lib/system/*.tbd"))
real = set()
for path in files:
    real |= names(path)

ours = names(sys.argv[1])
missing = sorted(ours - real)
print(f"{len(ours)} names in {sys.argv[1]}, {len(real)} in {len(files)} files of {sdk}; {len(missing)} missing")
for name in missing:
    print(f"  missing {name}")
sys.exit(1 if missing else 0)
