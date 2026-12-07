# SPDX-License-Identifier: Apache-2.0
# cmake -DEMULATOR=<command, | between arguments> -DELF=<failing.elf> -P verdict.cmake
string(REPLACE "|" ";" emulator "${EMULATOR}")
execute_process(COMMAND ${emulator} -kernel "${ELF}"
    RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE out TIMEOUT 8)
message(STATUS "console:\n${out}")
if(NOT status STREQUAL "1")
    message(FATAL_ERROR "a failed Module Test exited with ${status}, not 1")
endif()
foreach(line
        "CHECK FAILED: 1u == 2u \\([^\n]*failing.c:15\\)\n"
        "FAILED: on purpose\n"
        "HasFailed after a failure\n"
        "zero: 0\n"
        "largest: 4294967295\n"
        "MODULE TEST FAIL, failures: 2\n")
    if(NOT out MATCHES "${line}")
        message(FATAL_ERROR "the console lacks: ${line}")
    endif()
endforeach()
foreach(line "1u == 1u" "HasFailed before" "MODULE TEST PASS")
    string(FIND "${out}" "${line}" at)
    if(NOT at EQUAL -1)
        message(FATAL_ERROR "the console has: ${line}")
    endif()
endforeach()
