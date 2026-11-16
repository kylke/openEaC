/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Stub Config — os-smoke: settings shared with Port assembly sources.
 * Included from assembler files: plain #defines only, no C declarations.
 */
#ifndef OS_CFG_S_H
#define OS_CFG_S_H

/* FPU context handling in the Port (lazy stacking enable, CPACR). Off: no FP use. */
#define OS_CFG_ASM_FPU_ENABLE 0U

#endif /* OS_CFG_S_H */
