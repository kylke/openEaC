# SPDX-License-Identifier: Apache-2.0
# cmake -DEMULATOR=<command, | between arguments> -DELF=<fault.elf> -P fault.cmake
string(REPLACE "|" ";" emulator "${EMULATOR}")
execute_process(COMMAND ${emulator} -kernel "${ELF}"
    RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE out TIMEOUT 8)
message(STATUS "console:\n${out}")
if(NOT status STREQUAL "2")
    message(FATAL_ERROR "an unexpected exception ended the run with ${status}, not 2")
endif()
foreach(line ".data and .bss set up\n" "unexpected exception 0x00b\n")
    string(FIND "${out}" "${line}" at)
    if(at EQUAL -1)
        message(FATAL_ERROR "the console lacks: ${line}")
    endif()
endforeach()
string(FIND "${out}" "returned from SVC" at)
if(NOT at EQUAL -1)
    message(FATAL_ERROR "the run went on after the exception")
endif()
