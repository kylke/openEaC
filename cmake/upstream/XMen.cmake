# SPDX-License-Identifier: Apache-2.0
#
# Upstream EasyXMen (the XMen/ submodule) as buildable components.
# Nothing here modifies Upstream; see adr/0001-upstream-is-read-only.md.

set(XMEN_ROOT "${PROJECT_SOURCE_DIR}/XMen" CACHE PATH "Upstream XMen checkout")
set(XMEN_RTOS "${XMEN_ROOT}/RTOS")

if(NOT EXISTS "${XMEN_RTOS}/Kernel/src/Os_Kernel.c")
    message(FATAL_ERROR "Upstream XMen not found at ${XMEN_ROOT}. Run: git submodule update --init")
endif()

# AUTOSAR common headers (Std_Types.h, ComStack_Types.h). Platform_Types.h comes
# from the Target.
add_library(xmen_common INTERFACE)
add_library(xmen::common ALIAS xmen_common)
target_include_directories(xmen_common INTERFACE "${XMEN_ROOT}/BSWCode/CommonInclude")

# ---------------------------------------------------------------------------
# OS (XMen/RTOS)
#
# The OS cannot be built once and shared: the Config is compiled into it. So
# xmen_add_os() creates one OS library per Application.
# ---------------------------------------------------------------------------
file(GLOB XMEN_OS_KERNEL_SOURCES CONFIGURE_DEPENDS "${XMEN_RTOS}/Kernel/src/*.c")
file(GLOB XMEN_OS_EXTEND_SOURCES CONFIGURE_DEPENDS "${XMEN_RTOS}/Extend/src/*.c")

# xmen_add_os(<name>
#     CONFIG <interface-lib>   Application Config headers (Stub Config or generated)
#     CONFIG_SOURCES <src...>  Application Config sources
#     TARGET <interface-lib>   Target's OS adaptation: include dirs as usual, plus
#                              target properties listing what to compile:
#                                EXS_OS_SOURCES      Upstream Port sources
#                                EXS_OS_OWN_SOURCES  project-owned MCU Layer sources
# )
# Creates static library <name>: Upstream kernel + extensions + Port, the Target's
# MCU Layer and the Application's Config, all compiled against that Config.
function(xmen_add_os name)
    cmake_parse_arguments(ARG "" "CONFIG;TARGET" "CONFIG_SOURCES" ${ARGN})
    if(NOT ARG_CONFIG OR NOT ARG_TARGET)
        message(FATAL_ERROR "xmen_add_os(${name}): CONFIG and TARGET are required")
    endif()

    get_target_property(port_sources ${ARG_TARGET} EXS_OS_SOURCES)
    if(NOT port_sources)
        message(FATAL_ERROR "xmen_add_os(${name}): ${ARG_TARGET} has no EXS_OS_SOURCES")
    endif()
    get_target_property(mcu_sources ${ARG_TARGET} EXS_OS_OWN_SOURCES)
    if(NOT mcu_sources)
        set(mcu_sources "")
    endif()

    add_library(${name} STATIC
        ${XMEN_OS_KERNEL_SOURCES}
        ${XMEN_OS_EXTEND_SOURCES}
        ${port_sources}
        ${mcu_sources}
        ${ARG_CONFIG_SOURCES}
    )

    # Overrides first, so a shadowed Upstream header wins (adr/0001).
    target_include_directories(${name} BEFORE PUBLIC "${PROJECT_SOURCE_DIR}/overrides/include")
    target_include_directories(${name} PUBLIC "${XMEN_RTOS}/Kernel/inc" "${XMEN_RTOS}/Extend/inc")
    target_link_libraries(${name}
        PUBLIC ${ARG_CONFIG} ${ARG_TARGET} exs::integration xmen::common
        PRIVATE exs::upstream_warnings
    )

    # The MCU Layer is project code: strict warnings even inside this library.
    if(mcu_sources)
        set_source_files_properties(${mcu_sources}
            TARGET_DIRECTORY ${name}
            PROPERTIES COMPILE_OPTIONS "${EXS_STRICT_WARNINGS}")
    endif()
endfunction()
