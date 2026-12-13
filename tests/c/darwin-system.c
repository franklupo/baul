// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Corsinvest Srl
//
// The macOS system beyond the C library, through the headers of Apple's projects: addresses and names
// (Libinfo), users, sysctl and ioctl (xnu), the mach interfaces mig generates (Libsyscall), dyld,
// libdispatch and complex numbers (Libm). A macOS test: test.sh runs it for the darwin targets only.

#include <arpa/inet.h>
#include <complex.h>
#include <dispatch/dispatch.h>
#include <mach-o/dyld.h>
#include <mach/mach.h>
#include <netdb.h>
#include <netinet/in.h>
#include <pwd.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/sysctl.h>
#include <unistd.h>

static void bump(void *counter) {
    (*(int *)counter)++;
}

int main(void) {
    struct in_addr address;
    if (inet_pton(AF_INET, "127.0.0.1", &address) != 1 || ntohl(address.s_addr) != 0x7f000001) {
        return 1;
    }
    struct addrinfo hints = {.ai_flags = AI_NUMERICHOST}, *found;
    if (getaddrinfo("127.0.0.1", "80", &hints, &found) != 0) {
        return 2;
    }
    freeaddrinfo(found);
    if (getpwuid(getuid()) == NULL) {
        return 3;
    }
    int cpus = 0;
    size_t size = sizeof cpus;
    if (sysctlbyname("hw.ncpu", &cpus, &size, NULL, 0) != 0 || cpus < 1) {
        return 4;
    }
    struct winsize window;
    (void)ioctl(STDIN_FILENO, TIOCGWINSZ, &window);
    vm_address_t page = 0;
    if (vm_allocate(mach_task_self(), &page, vm_page_size, VM_FLAGS_ANYWHERE) != KERN_SUCCESS) {
        return 5;
    }
    vm_deallocate(mach_task_self(), page, vm_page_size);
    if (_dyld_image_count() == 0) {
        return 6;
    }
    int counter = 0;
    dispatch_sync_f(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), &counter, bump);
    if (counter != 1) {
        return 7;
    }
    double complex root = csqrt(-4.0);
    if (cimag(root) < 1.99 || cimag(root) > 2.01) {
        return 8;
    }
    printf("ok darwin-system\n");
    return 0;
}
