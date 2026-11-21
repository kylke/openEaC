# SPDX-License-Identifier: Apache-2.0
#
# Test Bed: builds Applications from the Modules on an emulated Target.
cmake_minimum_required(VERSION 3.25)

project(easyxmen-sim LANGUAGES C ASM)

set(EXS_TARGET "" CACHE STRING "Target to build for (a directory under targets/)")
if(NOT EXS_TARGET OR NOT EXISTS "${PROJECT_SOURCE_DIR}/targets/${EXS_TARGET}/target.cmake")
    message(FATAL_ERROR "Set EXS_TARGET to one of the directories under targets/ (use a CMake preset)")
endif()

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
add_compile_options($<$<CONFIG:Debug>:-Og> -g3)

include(CTest)
include(cmake/Exs.cmake)
# The Target first: its CPU flags apply to every library created after it.
include(targets/${EXS_TARGET}/target.cmake)
include(../modules/modules.cmake)

add_subdirectory(libs/scenario)

# Every directory under apps/ is an Application.
file(GLOB app_dirs LIST_DIRECTORIES true "${PROJECT_SOURCE_DIR}/apps/*")
foreach(app_dir IN LISTS app_dirs)
    if(EXISTS "${app_dir}/CMakeLists.txt")
        add_subdirectory("${app_dir}")
    endif()
endforeach()

# Tests of the Domains and Module Generators, and of the Modules' Upstream copies.
exs_add_generator_tests()
find_package(Python3 REQUIRED COMPONENTS Interpreter)
add_test(NAME upstream-copies-up-to-date
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/gather-upstream" --all --check)
set_tests_properties(upstream-copies-up-to-date PROPERTIES LABELS "modules")

# Network deliveries of vehicle makers are used as delivered (adr/0009).
add_test(NAME network-deliveries-up-to-date
    COMMAND Python3::Interpreter "${PROJECT_SOURCE_DIR}/../tools/check-deliveries")
set_tests_properties(network-deliveries-up-to-date PROPERTIES LABELS "networks")

# Black-box Tests of the ECU Applications (adr/0008).
add_subdirectory(blackbox)
