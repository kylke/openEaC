# SPDX-License-Identifier: Apache-2.0
#
# Target: QEMU mps2-an386 (Arm MPS2 board, AN386 image, Cortex-M4, single core).
#
# A Target provides:
#   eac::target_platform Platform_Types.h for the CPU, for the Common Module
#   eac::target_os       OS adaptation for the Os Module: which Upstream Port, and the MCU Layer
#   eac::target_runtime  startup, linker script, console and exit (Target.h)
#   eac::target_can      CAN driver for the CanIf Module of an ECU Application: a simulated
#                        controller on the step protocol (Can.h)
#   EAC_TARGET_DESCRIPTION  the Target Description (target.star)
#   EAC_TARGET_EMULATOR  command line that runs a Module Test's ELF when followed by -kernel <elf>
#   EAC_TARGET_EMULATOR_TOOL  the variable holding the emulator program: what tests running it NEED
#                        (eac_add_test(), cmake/Tools.cmake)
#   eac_target_ecu_emulator()  command line that runs an ECU Application (adr/0013)
#   eac_target_debug_emulator()  the same command lines for a run under gdb
#   tests/               (optional) tests of the Target's own code, added by the Test Bed

set(EAC_TARGET_DIR "${CMAKE_CURRENT_LIST_DIR}")

# ---- CPU and ABI (applies to everything built for this Target) ------------
# FPU off for C code (soft float). The Port's context-switch assembly contains
# FPU instructions (only executed when FP context is active), so the assembler
# still needs to know the FPU.
add_compile_options(
    -mcpu=cortex-m4 -mthumb -mfloat-abi=soft
    -ffunction-sections -fdata-sections
    # The Port assembly includes C headers: always run the preprocessor.
    $<$<COMPILE_LANGUAGE:ASM>:-xassembler-with-cpp>
    $<$<COMPILE_LANGUAGE:ASM>:-Wa,-mfpu=fpv4-sp-d16>
)
add_link_options(
    -mcpu=cortex-m4 -mthumb -mfloat-abi=soft
    -nostartfiles --specs=nano.specs --specs=nosys.specs
    -Wl,--gc-sections
)

# ---- AUTOSAR platform types (Platform_Types.h), used by the Common Module ----
add_library(eac_target_platform INTERFACE)
add_library(eac::target_platform ALIAS eac_target_platform)
target_include_directories(eac_target_platform INTERFACE "${EAC_TARGET_DIR}/platform/include")

# ---- the Target Description (target.star), read by the Config Generator ------
# Our C code reads its numbers in Target_Numbers.h, written here, so that both
# always agree. target.star writes each as a literal, on a line of its own.
set(EAC_TARGET_DESCRIPTION "${EAC_TARGET_DIR}/target.star")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${EAC_TARGET_DESCRIPTION}")
file(STRINGS "${EAC_TARGET_DESCRIPTION}" _found REGEX "^[ \t]*can_controller\\(")
list(LENGTH _found _count)
if(NOT _count EQUAL 1)
    message(FATAL_ERROR "${EAC_TARGET_DESCRIPTION}: ${_count} CAN controllers: the driver mcal/CanSim has one")
endif()
foreach(_number IN ITEMS system_timer_clock_hz isr_priority_max id transmit_object receive_object)
    file(STRINGS "${EAC_TARGET_DESCRIPTION}" _found REGEX "^[ \t]*${_number} = [0-9]+,")
    list(LENGTH _found _count)
    if(NOT _count EQUAL 1)
        message(FATAL_ERROR "${EAC_TARGET_DESCRIPTION}: ${_count} lines `${_number} = <number>,`, not one")
    endif()
    string(REGEX REPLACE "^[ \t]*${_number} = ([0-9]+),.*" "\\1" TARGET_${_number} "${_found}")
endforeach()
configure_file("${EAC_TARGET_DIR}/Target_Numbers.h.in" "${CMAKE_CURRENT_BINARY_DIR}/target-numbers/Target_Numbers.h" @ONLY)
add_library(eac_target_numbers INTERFACE)
target_include_directories(eac_target_numbers INTERFACE "${CMAKE_CURRENT_BINARY_DIR}/target-numbers")

# ---- OS adaptation: the Os Module's Port for this CPU, and our MCU Layer -----
add_library(eac_target_os INTERFACE)
add_library(eac::target_os ALIAS eac_target_os)
target_include_directories(eac_target_os INTERFACE "${EAC_TARGET_DIR}/mcu/include")
target_link_libraries(eac_target_os INTERFACE eac_module_Common eac_target_numbers)
file(GLOB mcu_sources CONFIGURE_DEPENDS "${EAC_TARGET_DIR}/mcu/src/*.c")
set_target_properties(eac_target_os PROPERTIES
    EAC_OS_PORT "ARMV7/CortexM"
    EAC_OS_OWN_SOURCES "${mcu_sources}"
)

# ---- CAN driver: a simulated controller on the step protocol ------------------
# Compiled with CanIf, per ECU Application (see modules/CanIf/CanIf.cmake): its
# frames go through the host's pipes (spec/step-protocol.md, mcal/README.md).
add_library(eac_target_can INTERFACE)
add_library(eac::target_can ALIAS eac_target_can)
target_include_directories(eac_target_can INTERFACE "${EAC_TARGET_DIR}/mcal/CanSim/include"
    # The driver reads the host's pipes (Target_Host.h, adr/0013).
    "${EAC_TARGET_DIR}/runtime/include")
target_link_libraries(eac_target_can INTERFACE eac_module_Common eac::integration eac_target_numbers)
set_target_properties(eac_target_can PROPERTIES
    EAC_CAN_SOURCES "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim.c;${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Step.c"
)

# ---- runtime: startup, console, exit -----------------------------------------
add_library(eac_target_runtime OBJECT
    "${EAC_TARGET_DIR}/runtime/src/Target_Startup.c"
    "${EAC_TARGET_DIR}/runtime/src/Target_Console.c"
    "${EAC_TARGET_DIR}/runtime/src/Target_Exit.c"
    "${EAC_TARGET_DIR}/runtime/src/Target_Host.c"
)
add_library(eac::target_runtime ALIAS eac_target_runtime)
target_include_directories(eac_target_runtime PUBLIC "${EAC_TARGET_DIR}/runtime/include")
target_link_libraries(eac_target_runtime PUBLIC eac_module_Common PRIVATE eac::strict_warnings)
target_link_options(eac_target_runtime INTERFACE "-T${EAC_TARGET_DIR}/runtime/mps2-an386.ld")
set_property(TARGET eac_target_runtime APPEND PROPERTY
    INTERFACE_LINK_DEPENDS "${EAC_TARGET_DIR}/runtime/mps2-an386.ld")

# ---- emulator ----------------------------------------------------------------
eac_find_tool(EAC_QEMU qemu-system-arm NEEDED_BY "the Module Tests and Black-box Tests")
set(EAC_TARGET_EMULATOR_TOOL EAC_QEMU)
eac_program_version(_qemu_version "${EAC_QEMU}" --version "version ([0-9][0-9.]*)")
eac_container_version(_container_qemu QEMU_VERSION)
eac_tool_version("QEMU" "${_qemu_version}" "${_container_qemu}")
set(EAC_TARGET_MACHINE
    ${EAC_QEMU} -M mps2-an386
    -display none -monitor none -serial stdio
    -semihosting-config enable=on,target=native
)
# Module Tests: -icount, emulated time follows the instructions executed (16 ns
# each), not the host clock, so a busy host cannot make timer ticks pile up: runs
# are deterministic. sleep=off skips idle time instead of waiting for it.
set(EAC_TARGET_EMULATOR ${EAC_TARGET_MACHINE} -icount shift=4,sleep=off)

# eac_target_ecu_emulator(<out-var> <pipes>): the command line (before -kernel
# <elf>) that runs an ECU Application in Simulation time (adr/0013): its CAN driver
# finds the pipes <pipes>.in and <pipes>.out (spec/step-protocol.md) on the
# emulator's command line. The CPU has a fixed speed, 32 ns an instruction (about
# 31 million a second), never the host's, so that runs are repeatable.
function(eac_target_ecu_emulator out pipes)
    string(REPLACE "," ",," pipes "${pipes}") # QEMU's own quoting
    set(emulator ${EAC_TARGET_MACHINE} -icount shift=5,sleep=off)
    list(TRANSFORM emulator REPLACE "^enable=on,target=native$" "enable=on,target=native,arg=step=${pipes}")
    if(NOT emulator MATCHES "arg=step=")
        message(FATAL_ERROR "eac_target_ecu_emulator(): no semihosting option in EAC_TARGET_MACHINE")
    endif()
    set(${out} ${emulator} PARENT_SCOPE)
endfunction()

# eac_target_debug_emulator(<out-var> <command...>): the emulator's command line for a
# run under gdb. A stop or a step in gdb counts as idle time for a moment. With sleep=off
# the emulator skips it, up to the next timer: often most of a 1 ms tick. With sleep=on it
# lasts as long as on the host: usually much less, more on a busy one. The run is as
# fast, since no program here waits idle (wfi).
function(eac_target_debug_emulator out)
    set(emulator ${ARGN})
    list(TRANSFORM emulator REPLACE ",sleep=off$" ",sleep=on")
    if(NOT emulator MATCHES ",sleep=on")
        message(FATAL_ERROR "eac_target_debug_emulator(): no sleep=off in ${ARGN}")
    endif()
    set(${out} ${emulator} PARENT_SCOPE)
endfunction()
