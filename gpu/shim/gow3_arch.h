/* SPDX-License-Identifier: GPL-2.0-or-later */
/* gow3 ARM64: the two x86 intrinsics the GPU code uses for short waits and timing. */
#pragma once
#if defined(__x86_64__) || defined(_M_X64)
#ifdef _MSC_VER
#include <intrin.h>
#else
#include <x86intrin.h>
#endif
#else
#include <stdint.h>
/* The generic timer. Its rate differs from the x86 TSC: only used for differences and logs. */
static inline uint64_t __rdtsc(void) {
    uint64_t value;
    __asm__ volatile("mrs %0, cntvct_el0" : "=r"(value));
    return value;
}
#define __builtin_ia32_pause() __asm__ volatile("yield")
#endif
