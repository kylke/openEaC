# SPDX-License-Identifier: Apache-2.0
#
# eac_module_toml_list(<out> <module.toml> <key>): the Module names of
# `<key> = [...]` in a Module's module.toml (`depends`, `uses`), written on one
# line at the start of the line, each name in double or single quotes (a TOML
# literal string, which the Config Generator reads too). CMake has no TOML
# parser; the Config Generator reads the same file with one. Any other form of
# the key is a fatal error, never a list silently cut short. modules.cmake uses
# it; testbed/cmake/tests/module-toml.cmake tests it.

function(eac_module_toml_list out file key)
    file(STRINGS "${file}" line REGEX "^[ \t]*${key}[ \t]*=")
    if(line AND NOT line MATCHES "^${key}[ \t]*=[^]]*\\]")
        message(FATAL_ERROR "${file}: write `${key} = [...]` on one line, "
            "at the start of the line: CMake reads only that form (got: ${line})")
    endif()
    string(REGEX MATCHALL "[\"'][A-Za-z0-9_]+[\"']" names "${line}")
    string(REGEX REPLACE "[\"']" "" names "${names}")
    set(${out} "${names}" PARENT_SCOPE)
endfunction()
