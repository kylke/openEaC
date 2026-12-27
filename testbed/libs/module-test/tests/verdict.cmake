# SPDX-License-Identifier: Apache-2.0
# What failing.c must do (cmake/expect-console.cmake).
set(status 1)
set(console
    "CHECK FAILED: 1u == 2u \\([^\n]*failing.c:15\\)\n"
    "FAILED: on purpose\n"
    "HasFailed after a failure\n"
    "zero: 0\n"
    "largest: 4294967295\n"
    "MODULE TEST FAIL, failures: 2\n")
set(no_console "1u == 1u" "HasFailed before" "MODULE TEST PASS")
