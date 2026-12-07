# SPDX-License-Identifier: Apache-2.0
#
# eac_module_toml_list(<out> <module.toml> <key>): the Module names of
# `<key> = [...]` in a Module's module.toml (`depends`, `uses`), written on one
# line at the start of the line, each name of letters, digits and underscores
# in double or single quotes (a TOML literal string, which the Config Generator
# reads too). Only what comes before the list's `]` is read, so a trailing
# comment (`uses = ["Com"] # was "CanIf"`) names no Module. CMake has no TOML
# parser; the Config Generator reads the same file with one. Any other form of
# the key is a fatal error, never a list silently cut short. modules.cmake uses
# it; testbed/cmake/tests/module-toml.cmake tests it.

function(eac_module_toml_list out file key)
    file(STRINGS "${file}" line REGEX "^[ \t]*${key}[ \t]*=")
    if(line AND NOT line MATCHES "^${key}[ \t]*=[^]]*\\]")
        message(FATAL_ERROR "${file}: write `${key} = [...]` on one line, "
            "at the start of the line: CMake reads only that form (got: ${line})")
    endif()
    set(names "")
    # No such line: no names (CMake 3.28 refuses a regex that matches the empty
    # string, as "^[^]]*" does on an empty line).
    if(line)
        string(REGEX MATCH "^[^]]*" list "${line}")
        string(REGEX MATCHALL "[\"'][A-Za-z0-9_]+[\"']" names "${list}")
        # Every quote must belong to a name read: a name of other characters
        # ("Mem-If", "") must stop the configure, not leave the list.
        string(REGEX MATCHALL "[\"']" quotes "${list}")
        list(LENGTH names count)
        list(LENGTH quotes quote_count)
        math(EXPR expected "2 * ${count}")
        if(NOT quote_count EQUAL expected)
            message(FATAL_ERROR "${file}: `${key}`: each Module name is letters, digits and "
                "underscores in quotes: CMake reads only that form (got: ${line})")
        endif()
        string(REGEX REPLACE "[\"']" "" names "${names}")
    endif()
    set(${out} "${names}" PARENT_SCOPE)
endfunction()
