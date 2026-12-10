// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Corsinvest Srl
//
// libm at run time (volatile inputs, so the compiler folds nothing), 128 bit integers (compiler-rt
// builtins on 64 bit targets) and printing a double.

#include <math.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    volatile double two = 2.0, half = 0.5;
    if (fabs(sqrt(two) * sqrt(two) - 2.0) > 1e-12) return 1;
    if (fabs(pow(two, 10.0) - 1024.0) > 1e-9) return 2;
    if (fabs(sin(half) * sin(half) + cos(half) * cos(half) - 1.0) > 1e-12) return 3;
    if (fabs(exp(log(two)) - 2.0) > 1e-12) return 4;
#ifdef __SIZEOF_INT128__
    volatile unsigned __int128 big = (unsigned __int128)1 << 100;
    volatile unsigned __int128 by = 3;
    if ((unsigned long long)((big / by) >> 64) != 0x555555555ULL) return 5;
#endif
    char text[32];
    snprintf(text, sizeof text, "%.3f", atan2(1.0, two));
    if (strcmp(text, "0.464") != 0) return 6;
    printf("ok math\n");
    return 0;
}
