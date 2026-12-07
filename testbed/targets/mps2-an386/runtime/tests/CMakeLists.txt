# SPDX-License-Identifier: Apache-2.0
#
# target-runtime-fault: the startup code (src/Target_Startup.c) sets up .data and
# .bss before main(), and an unexpected exception says which on the console and
# ends the run with status 2, at once rather than at a test's timeout.
add_executable(target-runtime-fault fault.c)
set_target_properties(target-runtime-fault PROPERTIES SUFFIX ".elf")
target_link_libraries(target-runtime-fault PRIVATE eac::target_runtime eac_module_Common eac::strict_warnings)
# The emulator's command line, its list separator kept through -D.
string(REPLACE ";" "|" emulator "${EAC_TARGET_EMULATOR}")
eac_add_test(NAME target-runtime-fault NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND "${CMAKE_COMMAND}" "-DEMULATOR=${emulator}" "-DELF=$<TARGET_FILE:target-runtime-fault>"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/fault.cmake")
set_tests_properties(target-runtime-fault PROPERTIES TIMEOUT 10 LABELS "target;${EAC_TARGET}")
