/*
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 Corsinvest Srl
 *
 * The Darwin names that the mach headers of xnu expect from the C library and from sys/cdefs.h, for
 * building migcom (bootstrap_cmds) on Linux. Only the build of the tool uses it: nothing of it goes in
 * the sysroot. recipes/darwin-sdk.sh includes it first in every file of migcom.
 */
#include <sys/types.h>
#include <stdint.h>

typedef unsigned int __darwin_natural_t;
typedef __darwin_natural_t __darwin_mach_port_name_t;
typedef __darwin_mach_port_name_t __darwin_mach_port_t;
typedef int __darwin_pid_t;
typedef unsigned int __darwin_uid_t;
typedef unsigned int __darwin_gid_t;
typedef long __darwin_intptr_t;
typedef unsigned long __darwin_size_t;
typedef __darwin_mach_port_t mach_port_t;
typedef unsigned char uuid_t[16];
#define _MACH_PORT_T
#define _UUID_T

#ifndef __has_feature
#define __has_feature(x) 0
#endif
#define __private_extern__
#define __unused
#define __kernel_ptr_semantics
#define __kernel_data_semantics
#define __kernel_dual_semantics
#define __API_AVAILABLE(...)
#define __API_DEPRECATED(...)
#define __API_DEPRECATED_WITH_REPLACEMENT(...)
#define __API_UNAVAILABLE(...)
#define __OSX_AVAILABLE(...)
#define __IOS_PROHIBITED
#define __WATCHOS_PROHIBITED
#define __TVOS_PROHIBITED
#define __DARWIN_ALIAS(x)
#define __CAST_AWAY_QUALIFIER(variable, qualifier, type) (type) (long)(variable)
#define __ptrauth(...)
#define __counted_by(n)
#define __sized_by(n)
#define __unsafe_indexable
#define __single
#define __ASSUME_PTR_ABI_SINGLE_BEGIN
#define __ASSUME_PTR_ABI_SINGLE_END
#define __enum_decl(_name, _type, ...) typedef _type _name; enum __VA_ARGS__
#define __enum_closed_decl(_name, _type, ...) typedef _type _name; enum __VA_ARGS__
#define __options_decl(_name, _type, ...) typedef _type _name; enum __VA_ARGS__
#define __options_closed_decl(_name, _type, ...) typedef _type _name; enum __VA_ARGS__
