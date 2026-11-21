/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Schedule Manager interface of Det. Det uses its exclusive area only for
 * recursion limits, which the Config leaves off, so entering and leaving it
 * does nothing.
 */
#ifndef SCHM_DET_H
#define SCHM_DET_H

#define SchM_Enter_Det_DET_EXCLUSIVE_AREA_1() ((void)0)
#define SchM_Exit_Det_DET_EXCLUSIVE_AREA_1()  ((void)0)

#endif /* SCHM_DET_H */
