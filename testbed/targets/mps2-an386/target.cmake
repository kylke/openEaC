# SPDX-License-Identifier: Apache-2.0
#
# Target: QEMU mps2-an386 (Arm MPS2 board, AN386 image, Cortex-M4, single core).
#
# A Target provides:
#   eac::target_os       OS adaptation for the Os Module: which Upstream Port, and the MCU Layer
#   eac::target_runtime  startup, linker script, console and exit (Target.h)
#   eac::target_can      CAN driver for the CanIf Module of an ECU Application: a simulated
#                        controller on a Bus Channel (Can.h)
#   EAC_TARGET_EMULATOR  command line that runs a Module Test's ELF when followed by -kernel <elf>
#   EAC_TARGET_EMULATOR_TOOL  the variable holding the emulator program: what tests running it NEED
#                        (eac_add_test(), cmake/Tools.cmake)
#   eac_target_ecu_emulator()  command line that runs an ECU Application (Bus Channels)
#   eac_target_step_emulator()  command line that runs it in Simulation time (step protocol)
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

# ---- OS adaptation: the Os Module's Port for this CPU, and our MCU Layer -----
add_library(eac_target_os INTERFACE)
add_library(eac::target_os ALIAS eac_target_os)
target_include_directories(eac_target_os INTERFACE "${EAC_TARGET_DIR}/mcu/include")
target_link_libraries(eac_target_os INTERFACE eac_module_Common)
file(GLOB mcu_sources CONFIGURE_DEPENDS "${EAC_TARGET_DIR}/mcu/src/*.c")
set_target_properties(eac_target_os PROPERTIES
    EAC_OS_PORT "ARMV7/CortexM"
    EAC_OS_OWN_SOURCES "${mcu_sources}"
)

# ---- CAN driver: a simulated controller on a Bus Channel ----------------------
# Compiled with CanIf, per ECU Application (see modules/CanIf/CanIf.cmake): its bus
# is a Bus Channel on UART1 (spec/bus-channel.md, mcal/README.md).
add_library(eac_target_can INTERFACE)
add_library(eac::target_can ALIAS eac_target_can)
target_include_directories(eac_target_can INTERFACE "${EAC_TARGET_DIR}/mcal/CanSim/include"
    # The driver reads the host's pipes in Simulation time (Target_Host.h, adr/0013).
    "${EAC_TARGET_DIR}/runtime/include")
target_link_libraries(eac_target_can INTERFACE eac_module_Common eac::integration)
set_target_properties(eac_target_can PROPERTIES
    EAC_CAN_SOURCES "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim.c;${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Channel.c;${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Step.c"
)

# The driver's numbers are written by hand in Can.h and CanSim.c: they must be the
# Target Description's (target.star), or CanIf and the driver disagree silently.
function(_eac_target_fact out file regex)
    file(STRINGS "${file}" lines REGEX "${regex}")
    if(NOT lines MATCHES "${regex}")
        message(FATAL_ERROR "${file}: no line matching ${regex}")
    endif()
    set(${out} "${CMAKE_MATCH_1}" PARENT_SCOPE)
endfunction()
set(_star "${EAC_TARGET_DIR}/target.star")
set(_can_h "${EAC_TARGET_DIR}/mcal/CanSim/include/Can.h")
set(_cansim_c "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim.c")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${_star}" "${_can_h}" "${_cansim_c}")
foreach(_fact IN ITEMS
        "id;CAN_SIM_CONTROLLER;${_can_h};#define CAN_SIM_CONTROLLER ([0-9]+)u"
        "transmit_object;CAN_SIM_HTH;${_can_h};#define CAN_SIM_HTH +\\(\\(Can_HwHandleType\\)([0-9]+)u\\)"
        "receive_object;CAN_SIM_HRH;${_can_h};#define CAN_SIM_HRH +\\(\\(Can_HwHandleType\\)([0-9]+)u\\)")
    list(GET _fact 0 _key)
    list(GET _fact 1 _macro)
    list(GET _fact 2 _file)
    list(GET _fact 3 _regex)
    _eac_target_fact(_in_star "${_star}" "^[ \t]*${_key} = ([0-9]+),")
    _eac_target_fact(_in_c "${_file}" "${_regex}")
    if(NOT _in_star EQUAL _in_c)
        message(FATAL_ERROR "${_file}: ${_macro} is ${_in_c}, but target.star says ${_key} = ${_in_star}")
    endif()
endforeach()
_eac_target_fact(_clock "${_star}" "system_timer_clock_hz = ([0-9]+),")
_eac_target_fact(_ticks "${_cansim_c}" "#define CANSIM_TIMER_TICKS_P_US \\(([0-9]+)u\\)")
math(EXPR _clock_ticks "${_clock} / 1000000")
if(NOT _clock_ticks EQUAL _ticks)
    message(FATAL_ERROR "${_cansim_c}: CANSIM_TIMER_TICKS_P_US is ${_ticks}, but target.star says system_timer_clock_hz = ${_clock}")
endif()

_eac_target_fact(_isr_max "${_star}" "isr_priority_max = ([0-9]+),")
_eac_target_fact(_prio_bits "${EAC_TARGET_DIR}/mcu/include/Os_Mcu_Config.h" "#define OS_MCU_NVIC_PRIO_BITS +\\(([0-9]+)U\\)")
math(EXPR _levels "(1 << ${_prio_bits}) - 1")
if(NOT _isr_max EQUAL _levels)
    message(FATAL_ERROR "mcu/include/Os_Mcu_Config.h: OS_MCU_NVIC_PRIO_BITS is ${_prio_bits} (top category-2 ISR priority ${_levels}), but target.star says isr_priority_max = ${_isr_max}")
endif()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${EAC_TARGET_DIR}/mcu/include/Os_Mcu_Config.h")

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

# ---- Target Description (read by the Config Generator) -----------------------
set(EAC_TARGET_DESCRIPTION "${EAC_TARGET_DIR}/target.star")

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

# eac_target_ecu_emulator(<out-var> <socket-prefix>): the command line (before
# -kernel <elf>) that runs an ECU Application. CAN controller 0, the only one the
# Target has, is a Bus Channel: UART1, served on socket <socket-prefix>.can0.sock;
# the emulator waits for its client before it starts the CPU. Emulated time
# still follows the instructions executed, but keeps up with the host clock
# while idle (sleep=on), since the Bus Sides live on the host.
function(eac_target_ecu_emulator out prefix)
    # A second controller would be a bus nobody serves: refuse it until it is wired.
    file(STRINGS "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/target.star" controllers REGEX "^[ \t]*can_controller\\(")
    list(LENGTH controllers count)
    if(count GREATER 1)
        message(FATAL_ERROR "target.star declares ${count} CAN controllers; eac_target_ecu_emulator() wires only can0")
    endif()
    set(${out} ${EAC_TARGET_MACHINE}
        -serial chardev:can0
        -chardev socket,id=can0,path=${prefix}.can0.sock,server=on,wait=on
        -icount shift=auto,sleep=on
        PARENT_SCOPE)
endfunction()

# eac_target_step_emulator(<out-var> <pipes>): the command line (before -kernel
# <elf>) that runs an ECU Application in Simulation time (adr/0013): its CAN driver
# finds the pipes <pipes>.in and <pipes>.out (spec/step-protocol.md) on the
# emulator's command line. The CPU has a fixed speed, 32 ns an instruction (about
# 31 million a second), never the host's, so that runs are repeatable.
function(eac_target_step_emulator out pipes)
    string(REPLACE "," ",," pipes "${pipes}") # QEMU's own quoting
    set(emulator ${EAC_TARGET_MACHINE} -icount shift=5,sleep=off)
    list(TRANSFORM emulator REPLACE "^enable=on,target=native$" "enable=on,target=native,arg=step=${pipes}")
    if(NOT emulator MATCHES "arg=step=")
        message(FATAL_ERROR "eac_target_step_emulator(): no semihosting option in EAC_TARGET_MACHINE")
    endif()
    set(${out} ${emulator} PARENT_SCOPE)
endfunction()
