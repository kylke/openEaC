# SPDX-License-Identifier: Apache-2.0
# cmake -P: eac_module_toml_names() reads depends and uses as the Config
# Generator's TOML parser does, so CMake links exactly the Modules it validates.
include("${CMAKE_CURRENT_LIST_DIR}/../../../modules/module_toml.cmake")

set(dir "${CMAKE_CURRENT_BINARY_DIR}/module-toml-test")
file(MAKE_DIRECTORY "${dir}")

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
message(STATUS "eac_module_toml_names: ok")
