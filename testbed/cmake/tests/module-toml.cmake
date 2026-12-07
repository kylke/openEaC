# SPDX-License-Identifier: Apache-2.0
# cmake -P: eac_module_toml_list() reads `depends` and `uses` from a Module's
# module.toml as the Config Generator does, names in double or single quotes,
# and stops the configure on a form it cannot read rather than drop a Module.
include("${CMAKE_CURRENT_LIST_DIR}/../../../modules/module_toml.cmake")

# Child run (-DTOML=<file> -DKEY=<key>): read one key, so that a fatal error can
# be seen from the parent run below.
if(DEFINED TOML)
    eac_module_toml_list(names "${TOML}" "${KEY}")
    message(STATUS "names: [${names}]")
    return()
endif()

set(dir "${CMAKE_CURRENT_BINARY_DIR}/module-toml-test")
file(REMOVE_RECURSE "${dir}")
file(MAKE_DIRECTORY "${dir}")
set(count 0)

function(toml_file out content)
    math(EXPR n "${count} + 1")
    set(count ${n} PARENT_SCOPE)
    set(file "${dir}/module${n}.toml")
    file(WRITE "${file}" "${content}")
    set(${out} "${file}" PARENT_SCOPE)
endfunction()

# Reads <key> of a module.toml made of <content>; expects the list <expected>.
macro(expect content key expected)
    toml_file(file "${content}")
    eac_module_toml_list(got "${file}" ${key})
    if(NOT got STREQUAL "${expected}")
        message(FATAL_ERROR "${key} of:\n${content}\n  got      [${got}]\n  expected [${expected}]")
    endif()
endmacro()

# Reads <key> of a module.toml made of <content>; expects a fatal error.
macro(expect_refused content key)
    toml_file(file "${content}")
    execute_process(
        COMMAND "${CMAKE_COMMAND}" "-DTOML=${file}" "-DKEY=${key}" -P "${CMAKE_CURRENT_LIST_FILE}"
        RESULT_VARIABLE result OUTPUT_VARIABLE output ERROR_VARIABLE output)
    string(REGEX REPLACE "[ \t\r\n]+" " " output "${output}") # CMake wraps long messages
    if(result EQUAL 0 OR NOT output MATCHES "CMake reads only that form")
        message(FATAL_ERROR "${key} of:\n${content}\n  not refused (exit ${result}):\n${output}")
    endif()
endmacro()

set(module [=[
[module]
name = "PduR"
depends = ["Common", "Arti", "Det", "IStdLib", "Os"]
uses = ["Com", "CanIf"]

[upstream]
code = ["BSWCode/PduR"]
docs = "PduR"
]=])
expect("${module}" depends "Common;Arti;Det;IStdLib;Os")
expect("${module}" uses "Com;CanIf")

expect([=[depends = ['Common', 'Det']]=] depends "Common;Det")
expect([=[depends = ["Common", 'Det']]=] depends "Common;Det")
expect([=[depends=["Common","Det"]]=] depends "Common;Det")
expect([=[depends = []]=] depends "")
expect([=[name = "Crc"]=] depends "")
expect([=[depends_on = ["Det"]]=] depends "")
# A trailing comment names no Module (TOML ignores it, so does the Config Generator).
expect([=[uses = ["Com"] # was "CanIf"]=] uses "Com")
expect([=[uses = ["Com"] # was ["CanIf"]]=] uses "Com")
expect([=[depends = [] # once 'Det']=] depends "")

expect_refused([=[  depends = ["Common"]]=] depends)
expect_refused("depends = [\n    \"Common\",\n]\n" depends)
# A name CMake cannot take is refused, not dropped from the list.
expect_refused([=[depends = ["Det", "Mem-If"]]=] depends)
expect_refused([=[uses = ['Com', "Can If"]]=] uses)
expect_refused([=[depends = ["Det", ""]]=] depends)

message(STATUS "eac_module_toml_list: ok")
