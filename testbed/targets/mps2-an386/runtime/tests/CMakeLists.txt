# SPDX-License-Identifier: Apache-2.0
#
# target-runtime-fault: the startup code (src/Target_Startup.c) sets up .data and
# .bss before main(), and an unexpected exception says which on the console and
# ends the run with status 2, at once rather than at a test's timeout.
eac_add_target_test(target-runtime-fault SOURCES fault.c EXPECT fault.cmake)
