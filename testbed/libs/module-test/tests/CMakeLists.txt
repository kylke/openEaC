# SPDX-License-Identifier: Apache-2.0
#
# module-test-library-verdict: every Module Test passes when the emulator exits 0,
# so a failed one must not. failing.c fails two checks out of three and logs
# values; verdict.cmake expects exit status 1, the failures counted and printed,
# and the values in decimal.
eac_add_target_test(module-test-library-verdict
    SOURCES failing.c
    LIBRARIES eac::module_test
    LABEL module-test-library
    EXPECT verdict.cmake)
