# SPDX-License-Identifier: Apache-2.0
#
# Test Bed: builds Applications from the Modules on an emulated Target.
cmake_minimum_required(VERSION 3.25)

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
include(cmake/Eac.cmake)
# The Target first: its CPU flags apply to every library created after it.
include(targets/${EAC_TARGET}/target.cmake)
include(../modules/modules.cmake)

add_subdirectory(libs/module-test)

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
find_package(Python3 REQUIRED COMPONENTS Interpreter)
add_test(NAME upstream-copies-up-to-date
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/gather-upstream" --all --check)
set_tests_properties(upstream-copies-up-to-date PROPERTIES LABELS "modules")

# OEM Deliveries are used as delivered (adr/0009).
add_test(NAME network-deliveries-up-to-date
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/check-deliveries")
set_tests_properties(network-deliveries-up-to-date PROPERTIES LABELS "networks")

# Project C files are formatted by clang-format.
add_test(NAME c-formatted
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/check-format")
set_tests_properties(c-formatted PROPERTIES LABELS "style")

# Black-box Tests of the ECU Applications (adr/0008).
add_subdirectory(blackbox)
