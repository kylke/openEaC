# SPDX-License-Identifier: Apache-2.0
#
# Test Bed: builds Applications from the Modules on an emulated Target.
cmake_minimum_required(VERSION 3.25)

# Tools: the dev container's, or the host's for a Host Run (adr/0011).
include(cmake/Tools.cmake)
if(EAC_HOST_RUN)
    eac_host_run_check_build_tools()
endif()

project(openEaC LANGUAGES C ASM)

set(EAC_TARGET "" CACHE STRING "Target to build for (a directory under targets/)")
if(NOT EAC_TARGET OR NOT EXISTS "${PROJECT_SOURCE_DIR}/targets/${EAC_TARGET}/target.cmake")
    message(FATAL_ERROR "Set EAC_TARGET to one of the directories under targets/ (use a CMake preset)")
endif()

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
add_compile_options($<$<CONFIG:Debug>:-Og> -g3)

include(CTest)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
include(cmake/Eac.cmake)
# The Target first: its CPU flags apply to every library created after it.
include(targets/${EAC_TARGET}/target.cmake)
include(../modules/modules.cmake)

add_subdirectory(libs/module-test)

# Tests of the Target's own code (its drivers), when it has some.
if(EXISTS "${EAC_TARGET_DIR}/tests/CMakeLists.txt")
    add_subdirectory("${EAC_TARGET_DIR}/tests" target-tests)
endif()

# Module Tests (adr/0010): modules/<Name>/tests/<test>/, on this Target.
eac_add_module_tests()

# Every directory under apps/ is an Application.
file(GLOB app_dirs LIST_DIRECTORIES true "${PROJECT_SOURCE_DIR}/apps/*")
foreach(app_dir IN LISTS app_dirs)
    if(EXISTS "${app_dir}/CMakeLists.txt")
        add_subdirectory("${app_dir}")
    endif()
endforeach()

# Tests of the Domains and Module Generators, and of the Modules' Upstream copies.
eac_add_generator_tests()
eac_container_version(container_gcc XPACK_GCC_VERSION)
eac_tool_version("Arm GCC" "${CMAKE_C_COMPILER_VERSION}" "${container_gcc}")
add_test(NAME upstream-copies-up-to-date
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/gather-upstream" --all --check)
set_tests_properties(upstream-copies-up-to-date PROPERTIES LABELS "modules")

# The scripts eac_add_application() writes quote what sh would split (cmake/Shell.cmake).
add_test(NAME cmake-shell-quoting COMMAND "${CMAKE_COMMAND}" -P "${PROJECT_SOURCE_DIR}/cmake/tests/shell.cmake")
set_tests_properties(cmake-shell-quoting PROPERTIES LABELS "tools")

# CMake reads each Module's depends and uses as the Config Generator does (modules/module_toml.cmake).
add_test(NAME cmake-module-toml COMMAND "${CMAKE_COMMAND}" -P "${PROJECT_SOURCE_DIR}/cmake/tests/module-toml.cmake")
set_tests_properties(cmake-module-toml PROPERTIES LABELS "tools")

# A Host Run compares each tool's version with the Containerfile's ARGs as cmake/Tools.cmake says.
add_test(NAME cmake-tool-versions COMMAND "${CMAKE_COMMAND}" -P "${PROJECT_SOURCE_DIR}/cmake/tests/tools.cmake")
set_tests_properties(cmake-tool-versions PROPERTIES LABELS "tools")

# OEM Deliveries are used as delivered (adr/0009).
add_test(NAME network-deliveries-up-to-date
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/check-deliveries")
set_tests_properties(network-deliveries-up-to-date PROPERTIES LABELS "networks")
# tools/check-deliveries refuses an edited Delivery, a file it does not list and a
# load() of one (tools/tests/check-deliveries-test, on a repository of its own).
add_test(NAME check-deliveries-tests
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/tests/check-deliveries-test")
set_tests_properties(check-deliveries-tests PROPERTIES LABELS "networks")

# Project C files are formatted by clang-format, at the Containerfile's exact
# CLANG_FORMAT_VERSION (tools/check-format refuses another). A Host Run with
# another version skips the check rather than fail it.
eac_find_tool(EAC_CLANG_FORMAT clang-format NEEDED_BY "c-formatted")
eac_program_version(clang_format_version "${EAC_CLANG_FORMAT}" --version "version ([0-9][0-9.]*)")
eac_container_version(container_clang_format CLANG_FORMAT_VERSION)
eac_tool_version("clang-format" "${clang_format_version}" "${container_clang_format}")
eac_version_matches(same "${clang_format_version}" "${container_clang_format}")
if(EAC_HOST_RUN AND EAC_CLANG_FORMAT AND NOT same)
    eac_skip_tool(EAC_CLANG_FORMAT "clang-format ${clang_format_version}, the project pins ${container_clang_format} (pip install clang-format==${container_clang_format})")
endif()
eac_add_test(NAME c-formatted NEEDS EAC_CLANG_FORMAT
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/check-format")
set_tests_properties(c-formatted PROPERTIES LABELS "style")

# Project Rust files are formatted by cargo fmt, each with its folder's rustfmt.toml.
# Clippy is a step of its own in CI (.github/workflows/tests.yml): it compiles every crate again.
eac_find_tool(EAC_RUSTFMT rustfmt NEEDED_BY "generator-formatted, blackbox-formatted")
foreach(crate IN ITEMS generator testbed/blackbox)
    cmake_path(GET crate FILENAME name)
    eac_add_test(NAME ${name}-formatted NEEDS EAC_RUSTFMT
        COMMAND "${EAC_CARGO}" fmt --check --manifest-path "${PROJECT_SOURCE_DIR}/../${crate}/Cargo.toml")
    set_tests_properties(${name}-formatted PROPERTIES LABELS "style")
endforeach()

# Black-box Tests of the ECU Applications (adr/0008).
add_subdirectory(blackbox)

# The tools' versions: printed in a Host Run, checked against the Containerfile in the dev container.
eac_report_tool_versions()
