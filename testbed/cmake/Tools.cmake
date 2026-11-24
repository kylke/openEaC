# SPDX-License-Identifier: Apache-2.0
#
# The tools the Test Bed builds and tests with, in the dev container or, for a
# Host Run (the host-* presets, EAC_HOST_RUN), installed on the host (adr/0011).
# The dev container is the reference: there a missing tool is an error. A Host
# Run is best effort: a missing build tool stops the configure, a missing test
# tool skips the tests that need it, and each tool whose version differs from
# the dev container's gets a warning.
#
#   eac_host_run_check_build_tools()     (before project()) stop when a build tool is missing
#   eac_find_tool(<var> <program> NEEDED_BY <what>)
#                                        find a tool tests run
#   eac_find_python_modules(<var> <description> <module...> NEEDED_BY <what>)
#                                        the Python interpreter, when it imports every module
#   eac_skip_tool(<var> <reason>)        (Host Run) the tests that need <var> are skipped
#   eac_add_test(NAME <name> [NEEDS <var...>] COMMAND <command...>)
#                                        add_test(), or a skipped test when a needed tool is not usable
#   eac_tool_version(<name> <version> <container-version>)
#                                        record a tool's version for eac_report_tool_versions()
#   eac_report_tool_versions()           (at the end) Host Run: print the versions, warn on each
#                                        difference; dev container: the test dev-container-versions
#
# The dev container's versions are the Containerfile's ARGs (eac_container_version()).

option(EAC_HOST_RUN "Use the tools installed on the host instead of the dev container's (best effort, adr/0011)" OFF)
set(EAC_CONTAINERFILE "${CMAKE_CURRENT_LIST_DIR}/../../tools/container/Containerfile")
cmake_path(NORMAL_PATH EAC_CONTAINERFILE)

function(eac_host_run_check_build_tools)
    set(missing "")
    foreach(program IN ITEMS arm-none-eabi-gcc cargo python3)
        find_program(found_${program} ${program} NO_CACHE)
        if(NOT found_${program})
            list(APPEND missing ${program})
        endif()
    endforeach()
    if(CMAKE_GENERATOR STREQUAL "Ninja" AND NOT CMAKE_MAKE_PROGRAM)
        find_program(found_ninja ninja NO_CACHE)
        if(NOT found_ninja)
            list(APPEND missing ninja)
        endif()
    endif()
    if(missing)
        list(JOIN missing ", " missing)
        message(FATAL_ERROR "Host Run: ${missing} not found on PATH. Install the tools listed in "
            "README.md (Host Run), or build in the dev container: ../tools/dev cmake --workflow --preset mps2-an386")
    endif()
endfunction()

# eac_container_version(<out> <arg>): the value of ARG <arg> in the Containerfile,
# up to its first '-' (XPACK_GCC_VERSION 15.2.1-1.1 is GCC 15.2.1).
function(eac_container_version out arg)
    file(STRINGS "${EAC_CONTAINERFILE}" line REGEX "^ARG ${arg}=")
    if(NOT line MATCHES "^ARG ${arg}=([^- ]+)")
        message(FATAL_ERROR "${EAC_CONTAINERFILE}: no ARG ${arg}")
    endif()
    set(${out} "${CMAKE_MATCH_1}" PARENT_SCOPE)
endfunction()

function(eac_find_tool var program)
    cmake_parse_arguments(ARG "" "NEEDED_BY" "" ${ARGN})
    find_program(${var} ${program})
    if(NOT ${var})
        if(NOT EAC_HOST_RUN)
            message(FATAL_ERROR "${program} not found: the dev container has it (run through tools/dev)")
        endif()
        eac_skip_tool(${var} "${program} not found")
        message(WARNING "Host Run: ${program} not found: skipping ${ARG_NEEDED_BY}")
    endif()
endfunction()

function(eac_find_python_modules var description)
    cmake_parse_arguments(ARG "" "NEEDED_BY" "" ${ARGN})
    list(JOIN ARG_UNPARSED_ARGUMENTS ", " modules)
    execute_process(COMMAND "${Python3_EXECUTABLE}" -c "import ${modules}"
        RESULT_VARIABLE result OUTPUT_QUIET ERROR_QUIET)
    if(result EQUAL 0)
        set(${var} "${Python3_EXECUTABLE}" PARENT_SCOPE)
        return()
    endif()
    set(${var} "${var}-NOTFOUND" PARENT_SCOPE)
    if(NOT EAC_HOST_RUN)
        message(FATAL_ERROR "${Python3_EXECUTABLE} cannot import ${modules}: the dev container has them (run through tools/dev)")
    endif()
    eac_skip_tool(${var} "${description} not found by ${Python3_EXECUTABLE}")
    message(WARNING "Host Run: ${Python3_EXECUTABLE} cannot import ${modules} (${description}): skipping ${ARG_NEEDED_BY}")
endfunction()

function(eac_skip_tool var reason)
    set_property(GLOBAL PROPERTY EAC_TOOL_${var}_SKIPPED "${reason}")
endfunction()

function(eac_add_test)
    cmake_parse_arguments(ARG "" "NAME" "NEEDS;COMMAND" ${ARGN})
    set(reasons "")
    foreach(var IN LISTS ARG_NEEDS)
        get_property(reason GLOBAL PROPERTY EAC_TOOL_${var}_SKIPPED)
        if(reason)
            list(APPEND reasons "${reason}")
        endif()
    endforeach()
    if(NOT reasons)
        add_test(NAME ${ARG_NAME} COMMAND ${ARG_COMMAND})
        return()
    endif()
    list(JOIN reasons "; " reasons)
    add_test(NAME ${ARG_NAME} COMMAND "${CMAKE_COMMAND}" -E echo "Host Run: skipped: ${reasons}")
    set_tests_properties(${ARG_NAME} PROPERTIES SKIP_REGULAR_EXPRESSION "Host Run: skipped: ")
endfunction()

# A version matches the container's when the container's is a prefix of it, cut at
# a dot: QEMU 10.2.1 matches 10.2; clang-format, pinned to 22.1.8, only matches 22.1.8.
function(eac_version_matches out version container)
    string(FIND "${version}." "${container}." at)
    if(at EQUAL 0)
        set(${out} TRUE PARENT_SCOPE)
    else()
        set(${out} FALSE PARENT_SCOPE)
    endif()
endfunction()

function(eac_tool_version name version container)
    set_property(GLOBAL APPEND PROPERTY EAC_TOOL_VERSIONS "${name}|${version}|${container}")
endfunction()

# eac_program_version(<out> <program> <args> <regex>): the first group of <regex>
# in the output of <program> <args>, or "unknown".
function(eac_program_version out program args regex)
    set(${out} unknown PARENT_SCOPE)
    if(NOT program)
        return()
    endif()
    execute_process(COMMAND "${program}" ${args} OUTPUT_VARIABLE text ERROR_QUIET RESULT_VARIABLE result)
    if(result EQUAL 0 AND text MATCHES "${regex}")
        set(${out} "${CMAKE_MATCH_1}" PARENT_SCOPE)
    endif()
endfunction()

function(eac_report_tool_versions)
    get_property(entries GLOBAL PROPERTY EAC_TOOL_VERSIONS)
    set(differences "")
    foreach(entry IN LISTS entries)
        string(REPLACE "|" ";" entry "${entry}")
        list(GET entry 0 name)
        list(GET entry 1 version)
        list(GET entry 2 container)
        eac_version_matches(same "${version}" "${container}")
        if(same)
            set(note "")
        elseif(version STREQUAL "unknown")
            set(note " (not found)")
        else()
            set(note " (the dev container has ${container})")
            list(APPEND differences "${name} ${version}|${container}")
        endif()
        if(EAC_HOST_RUN)
            message(STATUS "Host Run: ${name} ${version}${note}")
        endif()
    endforeach()
    if(EAC_HOST_RUN)
        foreach(difference IN LISTS differences)
            string(REPLACE "|" ", the dev container has " difference "${difference}")
            message(WARNING "Host Run: ${difference}: results may differ from the dev container's")
        endforeach()
    elseif(DEFINED ENV{EAC_DEV_CONTAINER})
        # The Containerfile's ARGs must say what the container really has, or Host
        # Runs are compared with the wrong versions.
        if(differences)
            list(JOIN differences "; " text)
            string(REPLACE "|" ", the Containerfile says " text "${text}")
            set(text "update the ARGs of tools/container/Containerfile: the dev container has ${text}")
        else()
            set(text "the Containerfile's ARGs match the container's tools")
        endif()
        add_test(NAME dev-container-versions COMMAND "${CMAKE_COMMAND}" -E echo "${text}")
        set_tests_properties(dev-container-versions PROPERTIES
            LABELS "tools" FAIL_REGULAR_EXPRESSION "update the ARGs")
    endif()
endfunction()
