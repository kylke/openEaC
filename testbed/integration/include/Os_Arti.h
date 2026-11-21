/* SPDX-License-Identifier: Apache-2.0 */
/*
 * ARTI tracing hooks for the OS. Tracing is not wired on the emulated Targets,
 * so every ARTI_TRACE(...) call compiles to nothing.
 */
#ifndef OS_ARTI_H
#define OS_ARTI_H

#define ARTI_TRACE(...) ((void)0)

#endif /* OS_ARTI_H */
