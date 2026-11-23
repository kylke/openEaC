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
#   eac_target_ecu_emulator()  command line that runs an ECU Application (Bus Channels)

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
target_include_directories(eac_target_can INTERFACE "${EAC_TARGET_DIR}/mcal/CanSim/include")
target_link_libraries(eac_target_can INTERFACE eac_module_Common eac::integration)
set_target_properties(eac_target_can PROPERTIES
    EAC_CAN_SOURCES "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim.c"
)

# ---- runtime: startup, console, exit -----------------------------------------
add_library(eac_target_runtime OBJECT
    "${EAC_TARGET_DIR}/runtime/src/Target_Startup.c"
    "${EAC_TARGET_DIR}/runtime/src/Target_Console.c"
    "${EAC_TARGET_DIR}/runtime/src/Target_Exit.c"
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
find_program(EAC_QEMU qemu-system-arm REQUIRED)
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
