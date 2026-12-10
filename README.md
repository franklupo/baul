# baul

A cross-platform C toolchain: clang, lld and a sysroot for every target, in one archive per host.
From any host, `clang --target=<triple> hello.c -o hello` builds a program for any target, with no
other flag and nothing else installed. It is built for Maola, which
compiles to C, and works on its own too.

*Baül* is "trunk" in the dialect of Brescia: everything you need for the journey, in one box.

Status: prototype (step 1), 3 targets and 3 hosts.

## Targets

| Name | Triple | libc |
|---|---|---|
| linux-x64 | `x86_64-unknown-linux-musl` | musl, static |
| windows-x64 | `x86_64-w64-mingw32` | mingw-w64 (UCRT), static |
| macos-arm64 | `arm64-apple-macos` | headers of Apple's open source releases, libSystem stub |

Hosts: windows-x64, linux-x64, macos-arm64.

## Use

```sh
tar xf baul-0.1.0-linux-x64.tar.xz
baul-0.1.0-linux-x64/bin/clang --target=x86_64-w64-mingw32 hello.c -o hello.exe
```

Each target has a config file next to clang (`bin/<triple>.cfg`) that clang reads by itself: it
gives the sysroot, lld and compiler-rt.

## Layout

```
versions.toml     every input, pinned with its sha256
targets.toml      the targets: triple, libc, architecture
cfg/              the config file of each libc, @NAME@ and @MIN@ filled in per target
recipes/          one script per component, the target or host as argument
  targets.sh      every target: sysroot (musl.sh, mingw.sh, darwin.sh) and compiler-rt.sh
  host.sh HOST    clang and lld of HOST's LLVM release + targets -> out/dist/baul-<v>-<HOST>.tar.xz
tests/            test.sh HOST ARCHIVE: compile tests/c for every target, run the native one
```

All recipes run on Linux, the host archives included. Windows and macOS runners only test.

## Licenses

baul itself is MIT. Each archive carries the license of every component in `licenses/`:
LLVM (Apache 2.0 with LLVM exception), musl (MIT), mingw-w64 (ZPL and others, via llvm-mingw),
macos-minimal-sdk (APSL 2.0, BSD style, public domain).

The macOS headers come from Apple's open source releases through
[macos-minimal-sdk](https://github.com/tinygo-org/macos-minimal-sdk). They are covered by the
Apple Public Source License 2.0 (https://opensource.apple.com/apsl/) and BSD style licenses, as
each file states. `libSystem.dylib` in the macOS sysroot is a stub built by baul from a list of
symbol names: it holds no code of Apple. Apple frameworks (Cocoa, Metal) are not included: for
those, bring the SDK and pass `-isysroot`.

## Prior art

- [xclang](https://github.com/clice-io/xclang) (Apache 2.0): the per-triple config files, the musl
  build flags, and the musl patches in `recipes/patches/musl` (upstream musl commits that fix
  security advisories against musl 1.2.6, to drop with the next release).
- [Zig](https://ziglang.org) (`zig cc`): the idea of one archive that cross compiles to every target.
- [llvm-mingw](https://github.com/mstorsjo/llvm-mingw): mingw-w64 and its compiler-rt, taken as built.
- [macos-minimal-sdk](https://github.com/tinygo-org/macos-minimal-sdk): open macOS headers and the
  libSystem symbol list.
