# SPDX-License-Identifier: Apache-2.0
# cmake -DEXPECT=<file> -P expect-console.cmake -- <command...>: runs the command
# (an ELF in the emulator) and fails unless it does what <file> says, which sets
#   status      its exit status
#   console     regular expressions its console must match
#   no_console  regular expressions its console must not match
cmake_policy(SET CMP0054 NEW) # quoted text is text, never a variable's name
include("${EXPECT}")
set(command "")
set(after_dashes FALSE)
math(EXPR last "${CMAKE_ARGC} - 1")
foreach(i RANGE ${last})
    if(after_dashes)
        list(APPEND command "${CMAKE_ARGV${i}}")
    elseif("${CMAKE_ARGV${i}}" STREQUAL "--")
        set(after_dashes TRUE)
    endif()
endforeach()

execute_process(COMMAND ${command}
    RESULT_VARIABLE got OUTPUT_VARIABLE out ERROR_VARIABLE out TIMEOUT 8)
message(STATUS "console:\n${out}")
if(NOT "${got}" STREQUAL "${status}")
    message(FATAL_ERROR "the run ended with ${got}, not ${status}")
endif()
foreach(line IN LISTS console)
    if(NOT "${out}" MATCHES "${line}")
        message(FATAL_ERROR "the console lacks: ${line}")
    endif()
endforeach()
foreach(line IN LISTS no_console)
    if("${out}" MATCHES "${line}")
        message(FATAL_ERROR "the console has: ${line}")
    endif()
endforeach()
