# SPDX-License-Identifier: Apache-2.0
#
# eac_module_toml_names(<out-var> <module.toml> <key>): the Module names of
# `<key> = [...]` in a module.toml, as the Config Generator reads them with its
# TOML parser. CMake has none, so the list must be on one line, at the start of
# the line; only what comes before its `]` is read, so a trailing comment
# (`uses = ["Com"] # was "CanIf"`) names no Module.

function(eac_module_toml_names out file key)
    file(STRINGS "${file}" line REGEX "^[ \t]*${key}[ \t]*=")
    if(line AND NOT line MATCHES "^${key}[ \t]*=[^]]*\\]")
        message(FATAL_ERROR "${file}: write `${key} = [...]` on one line, "
            "at the start of the line: CMake reads only that form (got: ${line})")
    endif()
    set(names "")
    # No such line: no names (and CMake 3.28 refuses a regex matching the empty
    # string, which "^[^]]*" does on an empty line).
    if(line)
        string(REGEX MATCH "^[^]]*" list "${line}")
        # "Name" or 'Name' (a TOML literal string, which the Config Generator reads too)
        string(REGEX MATCHALL "[\"'][A-Za-z0-9_]+[\"']" names "${list}")
        string(REGEX REPLACE "[\"']" "" names "${names}")
    endif()
    set(${out} "${names}" PARENT_SCOPE)
endfunction()
