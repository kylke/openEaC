/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Memory mapping for the OS (AUTOSAR MemMap pattern).
 *
 * Upstream wraps every object in OS_START_SEC_<x> / OS_STOP_SEC_<x> defines
 * followed by #include "Os_MemMap.h". On the emulated Targets everything goes to
 * the default sections, so this header intentionally maps nothing: the repeated
 * empty #defines are identical redefinitions, which C allows.
 *
 * No include guard on purpose: MemMap headers are included many times.
 */
