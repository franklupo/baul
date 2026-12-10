// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Corsinvest Srl
//
// Threads, a mutex, C11 atomics and thread local storage.

#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>

enum { THREADS = 4, ROUNDS = 100000 };

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static long locked_total;
static atomic_long atomic_total;
static _Thread_local intptr_t own;

static void *work(void *arg) {
    (void)arg;
    for (int i = 0; i < ROUNDS; i++) {
        own++;
        atomic_fetch_add(&atomic_total, 1);
        pthread_mutex_lock(&lock);
        locked_total++;
        pthread_mutex_unlock(&lock);
    }
    return (void *)own;
}

int main(void) {
    pthread_t threads[THREADS];
    for (int i = 0; i < THREADS; i++)
        if (pthread_create(&threads[i], NULL, work, NULL) != 0) return 1;
    for (int i = 0; i < THREADS; i++) {
        void *result;
        pthread_join(threads[i], &result);
        if ((intptr_t)result != ROUNDS) return 2;
    }
    if (locked_total != THREADS * ROUNDS || atomic_load(&atomic_total) != THREADS * ROUNDS || own != 0)
        return 3;
    printf("ok thread\n");
    return 0;
}
