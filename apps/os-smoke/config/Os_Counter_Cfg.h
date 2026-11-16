/* SPDX-License-Identifier: Apache-2.0 */
/* Stub Config — os-smoke: counter ids. */
#ifndef OS_COUNTER_CFG_H
#define OS_COUNTER_CFG_H

#define SystemTimer_Core0 ((CounterType)0U) /* hardware counter, 1 tick = 1 ms */

#define OSMAXALLOWEDVALUE_SystemTimer_Core0 0x7FFFFFFFUL
#define OSTICKSPERBASE_SystemTimer_Core0    1UL
#define OSMINCYCLE_SystemTimer_Core0        1UL
#define OSTICKDURATION_SystemTimer_Core0    1000000UL /* ns */

#endif /* OS_COUNTER_CFG_H */
