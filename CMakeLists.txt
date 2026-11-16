# SPDX-License-Identifier: Apache-2.0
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
include(cmake/upstream/XMen.cmake)
include(cmake/Exs.cmake)
include(targets/${EXS_TARGET}/target.cmake)

add_subdirectory(libs/scenario)

# Every directory under apps/ is an Application.
file(GLOB app_dirs LIST_DIRECTORIES true "${PROJECT_SOURCE_DIR}/apps/*")
foreach(app_dir IN LISTS app_dirs)
    if(EXISTS "${app_dir}/CMakeLists.txt")
        add_subdirectory("${app_dir}")
    endif()
endforeach()
