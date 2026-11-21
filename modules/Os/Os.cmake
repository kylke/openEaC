# SPDX-License-Identifier: Apache-2.0
#
# Os Module: EasyXMen kernel and extensions. The Config is compiled into the
# kernel, so the Os library is built per Application.
#
# The Port and the MCU Layer depend on the Target. eac::target_os provides:
#   EAC_OS_PORT          property: Port under impl/RTOS/Portable/Processor/, e.g. ARMV7/CortexM
#   EAC_OS_OWN_SOURCES   property: the Target's MCU Layer sources (project code)
#   include directories of the MCU Layer

eac_module(Os
    SOURCES impl/RTOS/Kernel/src/*.c impl/RTOS/Extend/src/*.c
    INCLUDES impl/RTOS/Kernel/inc impl/RTOS/Extend/inc
    LINK eac::target_os eac::integration
)

function(eac_module_Os_setup lib)
    get_property(dir GLOBAL PROPERTY EAC_MODULE_Os_DIR)
    get_target_property(port eac::target_os EAC_OS_PORT)
    if(NOT port)
        message(FATAL_ERROR "Os: eac::target_os does not set EAC_OS_PORT")
    endif()
    set(port_dir "${dir}/impl/RTOS/Portable/Processor/${port}")
    if(NOT EXISTS "${port_dir}")
        message(FATAL_ERROR "Os: Port ${port} is not in the Os Module: add it to code in modules/Os/module.toml and rerun tools/gather-upstream Os")
    endif()
    file(GLOB port_c CONFIGURE_DEPENDS "${port_dir}/src/*.c")
    file(GLOB port_asm CONFIGURE_DEPENDS "${port_dir}/src/gcc/*.s")
    set_source_files_properties(${port_asm} TARGET_DIRECTORY ${lib} PROPERTIES LANGUAGE ASM)
    target_sources(${lib} PRIVATE ${port_c} ${port_asm})
    target_include_directories(${lib} PUBLIC "${port_dir}/inc" "${port_dir}/inc/gcc")

    # The MCU Layer is project code: strict warnings, even inside this library.
    get_target_property(mcu eac::target_os EAC_OS_OWN_SOURCES)
    if(mcu)
        target_sources(${lib} PRIVATE ${mcu})
        set_source_files_properties(${mcu} TARGET_DIRECTORY ${lib} PROPERTIES COMPILE_OPTIONS "${EAC_STRICT_WARNINGS}")
    endif()
endfunction()
