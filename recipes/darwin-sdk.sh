#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Corsinvest Srl
#
# darwin-sdk.sh [DEST]: the macOS headers of baul in DEST/usr/include (default $WORK/darwin-sdk), the
# same for x86_64 and arm64, as Apple's SDK. Every header comes from Apple's open source releases
# (apple-oss-distributions, the projects of versions.toml [apple]) and is installed as the build of
# its project installs it:
#   - xnu: the header lists of its Makefiles (recipes/darwin/xnu-headers.mk reads them), through
#     unifdef with the flags of xnu's public headers;
#   - the mach headers of Libsyscall: the lists of libsyscall/xcodescripts/mach_install_mig.sh, the
#     interfaces generated from their .defs by mig (bootstrap_cmds, built here);
#   - Libc and Libinfo: their install scripts, run as they are;
#   - AvailabilityVersions: its availability script generates the headers from its templates;
#   - the other projects: the files of recipes/darwin/headers.txt.
# TargetConditionals.h is baul's (recipes/darwin/TargetConditionals.h): Apple's is not open source.
# Needs unifdef, ed, perl, python3, bison, flex, patch and a C compiler for the build machine (cc).

source "$(dirname "$0")/lib.sh"

dest=${1:-$WORK/darwin-sdk}
here=$ROOT/recipes/darwin
src=$WORK/src/apple
tmp=$WORK/darwin-tmp
for tool in unifdef ed perl python3 bison flex cc make patch; do
    command -v "$tool" > /dev/null || fail "darwin-sdk.sh needs $tool"
done

# apple PROJECT: the folder of PROJECT, unpacked once from its archive.
apple() {
    local tag sha dir
    read -r tag sha <<< "$(version apple "$1")"
    [ -n "$sha" ] || fail "no $1 in versions.toml [apple]"
    dir=$src/$tag
    if [ ! -d "$dir" ]; then
        rm -rf "$dir.part"
        extract "$(fetch "https://github.com/apple-oss-distributions/$1/archive/refs/tags/$tag.tar.gz" "$sha" "$tag.tar.gz")" "$dir.part"
        mv "$dir.part" "$dir"
    fi
    echo "$dir"
}

# put FILE DIR [UNIFDEF FLAGS...]: copies FILE into DIR under usr/include, through unifdef when flags are given.
put() {
    local file=$1 dir=$inc/$2
    shift 2
    [ -f "$file" ] || fail "no $file"
    mkdir -p "$dir"
    if [ $# -gt 0 ]; then
        unifdef "$@" "$file" > "$dir/$(basename "$file")" || [ $? -eq 1 ] || fail "unifdef $file"
    else
        cp "$file" "$dir/"
    fi
}

rm -rf "$dest" "$tmp"
inc=$dest/usr/include
mkdir -p "$inc" "$tmp"
xnu=$(apple xnu)

# AvailabilityVersions: Availability*.h and os/availability.h, generated as its CMakeLists.txt does.
av=$(apple AvailabilityVersions)
read -r av_tag _ <<< "$(version apple AvailabilityVersions)"
python3 "$av/availability" --av_version "${av_tag#*-}" --preprocess "$av/availability" "$tmp/availability.pl"
chmod +x "$tmp/availability.pl"
for header in Availability.h AvailabilityInternal.h AvailabilityInternalLegacy.h AvailabilityMacros.h AvailabilityVersions.h; do
    python3 "$tmp/availability.pl" --preprocess "$av/templates/$header" "$inc/$header"
done
mkdir -p "$inc/os"
python3 "$tmp/availability.pl" --preprocess "$av/templates/os_availability.h" "$inc/os/availability.h"

# xnu: the public headers of bsd, osfmk and libkern for x86_64 and arm64 (the other folders go to
# frameworks). The flags are SINCFRAME_UNIFDEF of makedefs/MakeInc.def for macOS; as xnu does, a
# header that is only comments after unifdef is not installed (its decomment tool says so).
platforms="MacOSX DriverKit ExclaveKit ExclaveCore iPhoneOS iPhoneOSNano tvOS AppleTVOS WatchOS XROS BridgeOS
    iPhoneSimulator iPhoneNanoSimulator tvSimulator AppleTVSimulator WatchSimulator XRSimulator"
xnu_flags=(-DXNU_PLATFORM_MacOSX)
for platform in $platforms; do
    [ "$platform" = MacOSX ] || xnu_flags+=("-UXNU_PLATFORM_$platform")
done
xnu_flags+=(-UMACH_KERNEL_PRIVATE -UBSD_KERNEL_PRIVATE -UIOKIT_KERNEL_PRIVATE -ULIBKERN_KERNEL_PRIVATE
    -ULIBSA_KERNEL_PRIVATE -UPEXPERT_KERNEL_PRIVATE -UXNU_KERNEL_PRIVATE -DMODULES_SUPPORTED
    -UKERNEL_PRIVATE -UKERNEL -UPRIVATE -UDRIVERKIT -UEXCLAVEKIT -UEXCLAVECORE -D_OPEN_SOURCE_
    -D__OPEN_SOURCE__ -USCHED_TEST_HARNESS)
# decomment.c includes Darwin's libc.h, the C library in one header.
mkdir -p "$tmp/decomment-include"
printf '#include <%s>\n' stdio.h stdlib.h string.h unistd.h fcntl.h > "$tmp/decomment-include/libc.h"
cc -std=gnu11 -O1 -w -I"$tmp/decomment-include" -o "$tmp/decomment" "$xnu/SETUP/decomment/decomment.c"
: > "$tmp/empty.mk"

# xnu_lists DIR ARCH: "<dir> <kind> <install dir> <file>" for DIR and the folders it installs from.
xnu_lists() {
    local dir=$1 arch=$2 out sub
    [ -f "$xnu/$dir/Makefile" ] || return 0
    out=$(make -s -C "$xnu/$dir" -f "$here/xnu-headers.mk" SRCROOT="$xnu" SOURCE="$xnu/$dir/" \
        MakeInc_cmd="$tmp/empty.mk" MakeInc_def="$tmp/empty.mk" MakeInc_rule="$tmp/empty.mk" MakeInc_dir="$tmp/empty.mk" \
        PLATFORM=MacOSX ARCH_CONFIG="$arch" CURRENT_ARCH_CONFIG="$arch" \
        SUPPORTED_EMBEDDED_PLATFORMS="iPhoneOS iPhoneOSNano tvOS AppleTVOS WatchOS XROS BridgeOS" \
        SUPPORTED_SIMULATOR_PLATFORMS="iPhoneSimulator iPhoneNanoSimulator tvSimulator AppleTVSimulator WatchSimulator XRSimulator" \
        print)
    awk -v dir="$dir" -F= '
        $1 == "MI_DIR" { mi = $2 } $1 == "MD_DIR" { md = $2 }
        $1 ~ /^M[ID](_GEN)?$/ {
            n = split($2, files, " ")
            for (i = 1; i <= n; i++) print dir, $1, ($1 ~ /^MI/ ? mi : md), files[i]
        }' <<< "$out"
    for sub in $(sed -n 's/^SUBDIRS=//p' <<< "$out"); do
        xnu_lists "$dir/$sub" "$arch"
    done
}

for arch in X86_64 ARM64; do
    for top in bsd osfmk libkern; do
        xnu_lists "$top" "$arch"
    done
done | sort -u > "$tmp/xnu.txt"
[ "$(wc -l < "$tmp/xnu.txt")" -gt 500 ] || fail "xnu: the header lists are too short ($(wc -l < "$tmp/xnu.txt"))"

# The headers xnu generates in bsd/sys: they need availability.pl where an SDK keeps it.
mkdir -p "$tmp/sdk/usr/local/libexec" "$tmp/gen"
cp "$tmp/availability.pl" "$tmp/sdk/usr/local/libexec/"
bash "$xnu/bsd/sys/make_posix_availability.sh" "$tmp/gen/_posix_availability.h"
bash "$xnu/bsd/sys/make_symbol_aliasing.sh" "$tmp/sdk" "$tmp/gen/_symbol_aliasing.h"
unifdef "$xnu/bsd/kern/syscalls.master" > "$tmp/gen/bsd.syscalls.master" || [ $? -eq 1 ] || fail "unifdef syscalls.master"
(cd "$tmp/gen" && bash "$xnu/bsd/kern/makesyscalls.sh" bsd.syscalls.master header > /dev/null)

while read -r dir kind folder file; do
    [ "$folder" = . ] && folder=
    case $kind in
        MI|MD) from=$xnu/$dir/$file ;;
        *) case $dir/$file in
               bsd/sys/_posix_availability.h|bsd/sys/_symbol_aliasing.h|bsd/sys/syscall.h) from=$tmp/gen/$file ;;
               *) log "xnu: $dir/$file, generated by its build, left out"; continue ;;
           esac ;;
    esac
    unifdef "${xnu_flags[@]}" "$from" > "$tmp/header" || [ $? -eq 1 ] || fail "unifdef $from"
    if [ -n "$("$tmp/decomment" "$tmp/header" r | tr -d ' \t\n')" ]; then
        mkdir -p "$inc/$folder"
        mv "$tmp/header" "$inc/$folder/$file"
    fi
done < "$tmp/xnu.txt"

# Libsyscall: the mach headers, the servers headers and the mig interfaces of mach_install_mig.sh, its
# lists read from the script. mig.sh of bootstrap_cmds preprocesses a .defs and hands it to migcom.
mig_script=$xnu/libsyscall/xcodescripts/mach_install_mig.sh
eval "$(sed -n '/^MIGS="/,/"$/p; /^MACH_HDRS="/,/"$/p; /^SERVER_HDRS="/,/"$/p' "$mig_script")"
# macOS is not one of its MIGS_PRIVATE_PLATFORMS: mach_vm.defs is public.
MIGS="$MIGS mach_vm.defs"
for header in $MACH_HDRS; do put "$xnu/libsyscall/mach/mach/$header" mach; done
for header in $SERVER_HDRS; do put "$xnu/libsyscall/mach/servers/$header" servers; done

bootstrap=$(apple bootstrap_cmds)
mig=$tmp/mig
mkdir -p "$mig/include/sys/_types" "$mig/include/machine" "$mig/include/libkern"
# The non mach headers that the mach headers include: mig-compat.h defines what they define.
for header in sys/_types.h sys/_types/_mach_port_t.h sys/_types/_uuid_t.h sys/appleapiopts.h \
        Availability.h libkern/OSByteOrder.h i386/_types.h; do
    mkdir -p "$mig/include/$(dirname "$header")"
    : > "$mig/include/$header"
done
echo '#include <limits.h>' > "$mig/include/machine/limits.h"
echo '#include <stdint.h>' > "$mig/include/machine/types.h"
(
    cd "$mig"
    bison -d -y -o parser.c "$bootstrap/migcom.tproj/parser.y" 2> /dev/null
    cp parser.h y.tab.h
    flex -o lexxer.c "$bootstrap/migcom.tproj/lexxer.l"
    # The sources of the migcom target of mig.xcodeproj.
    files=()
    for name in error global header mig routine server statement string type user utils; do
        files+=("$bootstrap/migcom.tproj/$name.c")
    done
    # gnu11: migcom names variables bool, a keyword of C23, the default of newer compilers.
    cc -std=gnu11 -O1 -w -D_DEFAULT_SOURCE "-DMIG_VERSION=\"${bootstrap##*/}\"" -include "$here/mig-compat.h" \
        -I. -I"$bootstrap/migcom.tproj" -Iinclude -I"$xnu/osfmk" -o migcom "${files[@]}" parser.c lexxer.c
)
llvm=$(builder)

# run_mig DEFS HEADER [FLAGS...]: the user header of DEFS, as mig -header does on a Mac. MACHINE_ARCH
# of mach_install_mig.sh: a 32 bit arm, so that the types are the largest.
run_mig() {
    local defs=$1 header=$2
    shift 2
    "$llvm/bin/clang" --no-default-config -E --target=armv7-apple-macos -nostdinc -D__MACH30__ "$@" \
        -I"$xnu/osfmk" -I"$(dirname "$defs")" -x c "$defs" \
        | "$mig/migcom" -novouchers -header "$header" -user /dev/null -server /dev/null -sheader /dev/null
}
mkdir -p "$inc/mach" "$inc/servers"
for defs in $MIGS; do
    name=$(basename "$defs" .defs)
    run_mig "$xnu/libsyscall/mach/$defs" "$tmp/$name.h" -DLIBSYSCALL_INTERFACE
    awk -f "$xnu/libsyscall/xcodescripts/filter_mig.awk" "$xnu/libsyscall/mach/add_attributes_to_mig.txt" \
        "$tmp/$name.h" > "$inc/mach/$name.h"
done
run_mig "$xnu/libsyscall/mach/servers/netname.defs" "$inc/servers/netname.h"

# Libc: xcodescripts/headers.sh, for macOS on x86_64 and arm64.
libc=$(apple Libc)
SRCROOT=$libc DSTROOT=$tmp/libc SDK_INSTALL_HEADERS_ROOT= DEPLOYMENT_LOCATION=YES PLATFORM_NAME=macosx \
    VARIANT_PLATFORM_NAME=macosx ARCHS="arm64 x86_64" DERIVED_FILES_DIR=$tmp/libc-derived \
    bash "$libc/xcodescripts/headers.sh" > "$tmp/libc.log" 2>&1 || { cat "$tmp/libc.log" >&2; fail "Libc headers.sh"; }
cp -r "$tmp/libc/usr/include/." "$inc/"

# Libinfo: xcodescripts/install_files.sh, the headers only (installhdrs).
libinfo=$(apple Libinfo)
(cd "$libinfo" && ACTION=installhdrs SRCROOT=$libinfo DSTROOT=$tmp/libinfo PLATFORM_NAME=macosx INSTALL_OWNER=$(id -un) \
    INSTALL_GROUP=$(id -gn) bash xcodescripts/install_files.sh > "$tmp/libinfo.log" 2>&1) \
    || { cat "$tmp/libinfo.log" >&2; fail "Libinfo install_files.sh"; }
cp -r "$tmp/libinfo/usr/include/." "$inc/"

# The other projects: recipes/darwin/headers.txt.
declare -A flags=()
while read -r project file folder rest; do
    case $project in ''|'#'*) continue ;; esac
    if [ "$project" = flags ]; then
        flags[$file]="$folder${rest:+ $rest}"
        continue
    fi
    dir=$(apple "$project")
    found=0
    for path in $dir/$file; do
        # shellcheck disable=SC2086 # the flags are words
        put "$path" "$folder" ${flags[$project]:-}
        found=1
    done
    [ -f "$path" ] && [ $found = 1 ] || fail "no $project/$file"
done < "$here/headers.txt"

cp "$here/TargetConditionals.h" "$inc/"
# baul's fixes, each marked in the file it changes: where the published source differs from the SDK.
for fix in "$here"/patches/*.patch; do
    patch -s -p1 -d "$inc" < "$fix" || fail "patch $fix"
done

# Only headers: the module maps and the like of the install scripts are left out.
find "$inc" -type f ! -name '*.h' -delete
find "$inc" -type d -empty -delete
chmod -R u+w "$dest"
rm -rf "$tmp"
log "macOS headers in $inc: $(find "$inc" -name '*.h' | wc -l)"
