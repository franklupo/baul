// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Corsinvest Srl
//
// Byte order: what the compiler says (__BYTE_ORDER__) must be what the machine does, also through
// the compiler-rt or libc byte swap. (s390x was the big endian target, currently disabled.)

#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    volatile uint32_t value = 0x01020304;
    unsigned char bytes[4];
    memcpy(bytes, (const void *)&value, sizeof bytes);
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
    if (bytes[0] != 1) return 1;
#else
    if (bytes[0] != 4) return 2;
#endif
    if (__builtin_bswap32(value) != 0x04030201) return 3;
    printf("ok endian\n");
    return 0;
}
