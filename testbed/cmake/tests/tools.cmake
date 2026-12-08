# SPDX-License-Identifier: Apache-2.0
# cmake -P: how a Host Run compares a tool's version with the dev container's
# (cmake/Tools.cmake): eac_container_version() reads a Containerfile ARG up to
# its first '-', and eac_version_matches() takes a version when the container's
# is a prefix of it cut at a dot.
include("${CMAKE_CURRENT_LIST_DIR}/../Tools.cmake")

macro(expect_match version container expected)
    eac_version_matches(got "${version}" "${container}")
    if(NOT got STREQUAL "${expected}")
        message(FATAL_ERROR "eac_version_matches(${version}, ${container}): got ${got}, expected ${expected}")
    endif()
endmacro()

# QEMU 10.2.1 matches 10.2; clang-format, pinned to 22.1.8, only matches 22.1.8.
expect_match(10.2.1 10.2 TRUE)
expect_match(10.2 10.2 TRUE)
expect_match(22.1.8 22.1.8 TRUE)
expect_match(22.1.80 22.1.8 FALSE)
expect_match(22.1.9 22.1.8 FALSE)
expect_match(22.1 22.1.8 FALSE)
expect_match(10.21 10.2 FALSE)
expect_match(110.2 10.2 FALSE)
expect_match(unknown 10.2 FALSE)

# The dev container's versions are the Containerfile's ARGs, up to the first '-'.
set(EAC_CONTAINERFILE "${CMAKE_CURRENT_BINARY_DIR}/tools-test.Containerfile")
file(WRITE "${EAC_CONTAINERFILE}" [=[
ARG QEMU_VERSION=10.2
ARG XPACK_GCC_VERSION=15.2.1-1.1
ARG XPACK_GCC_SHA256=da6a
ARG CLANG_FORMAT_VERSION=22.1.8
]=])
macro(expect_container arg expected)
    eac_container_version(got ${arg})
    if(NOT got STREQUAL "${expected}")
        message(FATAL_ERROR "eac_container_version(${arg}): got ${got}, expected ${expected}")
    endif()
endmacro()
expect_container(QEMU_VERSION 10.2)
expect_container(XPACK_GCC_VERSION 15.2.1)
expect_container(CLANG_FORMAT_VERSION 22.1.8)

# The ARGs of the real Containerfile can be read.
set(EAC_CONTAINERFILE "${CMAKE_CURRENT_LIST_DIR}/../../../tools/container/Containerfile")
foreach(arg IN ITEMS QEMU_VERSION XPACK_GCC_VERSION CLANG_FORMAT_VERSION)
    eac_container_version(version ${arg})
    if(NOT version MATCHES "^[0-9]+(\\.[0-9]+)*$")
        message(FATAL_ERROR "Containerfile: ARG ${arg} reads as `${version}`, not a version")
    endif()
endforeach()

message(STATUS "Tools.cmake versions: ok")
