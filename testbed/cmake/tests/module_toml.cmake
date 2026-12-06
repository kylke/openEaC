# SPDX-License-Identifier: Apache-2.0
# cmake -P: eac_module_toml_names() reads depends and uses as the Config
# Generator's TOML parser does, so CMake links exactly the Modules it validates.
include("${CMAKE_CURRENT_LIST_DIR}/../../../modules/module_toml.cmake")

set(dir "${CMAKE_CURRENT_BINARY_DIR}/module-toml-test")
file(MAKE_DIRECTORY "${dir}")

# Run by expect_refused() below, in a cmake -P of its own: read and stop.
if(DEFINED refused_key)
    eac_module_toml_names(got "${dir}/module.toml" ${refused_key})
    return()
endif()

function(expect toml key expected)
    file(WRITE "${dir}/module.toml" "${toml}\n")
    eac_module_toml_names(got "${dir}/module.toml" ${key})
    if(NOT got STREQUAL expected)
        message(FATAL_ERROR "${key} of [${toml}]:\n  got      [${got}]\n  expected [${expected}]")
    endif()
endfunction()

expect("depends = [\"Det\", \"Common\"]" depends "Det;Common")
expect("uses = ['Com', \"CanIf\"]" uses "Com;CanIf")
expect("uses = [\"Com\"] # was \"CanIf\"" uses "Com")
expect("depends = [] # once \"Det\"" depends "")
expect("[module]\nname = \"PduR\"\ndepends = [\"Det\"]\nuses = [\"Com\", \"CanIf\"]" uses "Com;CanIf")
expect("name = \"Crc\"" uses "")

# A form CMake cannot read stops the configure rather than link other Modules.
function(expect_refused toml key)
    file(WRITE "${dir}/module.toml" "${toml}\n")
    execute_process(COMMAND "${CMAKE_COMMAND}" -D "refused_key=${key}" -P "${CMAKE_CURRENT_FUNCTION_LIST_FILE}"
        RESULT_VARIABLE result OUTPUT_QUIET ERROR_VARIABLE error)
    string(REGEX REPLACE "[ \t\n]+" " " error "${error}") # CMake wraps its messages
    if(result EQUAL 0 OR NOT error MATCHES "write `${key} = \\[\\.\\.\\.\\]` on one line")
        message(FATAL_ERROR "${key} of [${toml}]: not refused (${result}): ${error}")
    endif()
endfunction()

expect_refused("  uses = [\"Com\"]" uses)
expect_refused("depends = [\n  \"Det\",\n]" depends)
message(STATUS "eac_module_toml_names: ok")
