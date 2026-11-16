/* SPDX-License-Identifier: Apache-2.0 */
/*
 * Stub Config — os-smoke: task ids.
 * Ordering is part of the Config Contract: extended tasks first, then basic
 * tasks, the idle task last (ranges in Os_TaskIdRange rely on it).
 */
#ifndef OS_TASK_CFG_H
#define OS_TASK_CFG_H

#define TaskWaiter        ((TaskType)0U) /* extended, prio 1, autostart */
#define TaskHigh          ((TaskType)1U) /* basic,    prio 3 */
#define TaskPeriodic      ((TaskType)2U) /* basic,    prio 2, activated by AlarmPeriodic */
#define Os_IdleTask_Core0 ((TaskType)3U) /* basic, prio 0, autostart, never terminates */

#endif /* OS_TASK_CFG_H */
