# SPDX-License-Identifier: Apache-2.0
#
# module-test-library-verdict: every Module Test passes when the emulator exits 0,
# so a failed one must not. failing.c fails two checks out of three and logs
# values; verdict.cmake runs it and expects exit status 1, the failures counted
# and printed, and the values in decimal.
add_executable(module-test-library-failing failing.c)
set_target_properties(module-test-library-failing PROPERTIES SUFFIX ".elf")
target_link_libraries(module-test-library-failing PRIVATE eac::module_test eac::target_runtime eac_module_Common eac::strict_warnings)
# The emulator's command line, its list separator kept through -D.
string(REPLACE ";" "|" emulator "${EAC_TARGET_EMULATOR}")
eac_add_test(NAME module-test-library-verdict NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND "${CMAKE_COMMAND}" "-DEMULATOR=${emulator}" "-DELF=$<TARGET_FILE:module-test-library-failing>"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/verdict.cmake")
set_tests_properties(module-test-library-verdict PROPERTIES TIMEOUT 10 LABELS "module-test-library;${EAC_TARGET}")
