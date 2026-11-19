# SPDX-License-Identifier: Apache-2.0
#
# Target: QEMU mps2-an386 (Arm MPS2 board, AN386 image, Cortex-M4, single core).
#
# A Target provides:
#   exs::target_os       OS adaptation for the Os Module: which Upstream Port, and the MCU Layer
#   exs::target_runtime  startup, linker script, console and exit (Target.h)
#   exs::target_can      CAN driver for the CanIf Module: the simulated bus (Can.h, CanSim.h)
#   EXS_TARGET_EMULATOR  command line that runs an ELF when followed by -kernel <elf>

set(EXS_TARGET_DIR "${CMAKE_CURRENT_LIST_DIR}")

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
add_library(exs_target_platform INTERFACE)
add_library(exs::target_platform ALIAS exs_target_platform)
target_include_directories(exs_target_platform INTERFACE "${EXS_TARGET_DIR}/platform/include")

# ---- OS adaptation: the Os Module's Port for this CPU, and our MCU Layer -----
add_library(exs_target_os INTERFACE)
add_library(exs::target_os ALIAS exs_target_os)
target_include_directories(exs_target_os INTERFACE "${EXS_TARGET_DIR}/mcu/include")
target_link_libraries(exs_target_os INTERFACE exs_module_Common)
file(GLOB mcu_sources CONFIGURE_DEPENDS "${EXS_TARGET_DIR}/mcu/src/*.c")
set_target_properties(exs_target_os PROPERTIES
    EXS_OS_PORT "ARMV7/CortexM"
    EXS_OS_OWN_SOURCES "${mcu_sources}"
)

# ---- CAN driver: the simulated bus, whose far end is the Scenario -------------
# Compiled with CanIf, per Application (see modules/CanIf/CanIf.cmake).
add_library(exs_target_can INTERFACE)
add_library(exs::target_can ALIAS exs_target_can)
target_include_directories(exs_target_can INTERFACE "${EXS_TARGET_DIR}/mcal/CanSim/include")
target_link_libraries(exs_target_can INTERFACE exs_module_Common)
set_target_properties(exs_target_can PROPERTIES
    EXS_CAN_SOURCES "${EXS_TARGET_DIR}/mcal/CanSim/src/CanSim.c"
)

# ---- runtime: startup, console, exit -----------------------------------------
add_library(exs_target_runtime OBJECT
    "${EXS_TARGET_DIR}/runtime/src/Target_Startup.c"
    "${EXS_TARGET_DIR}/runtime/src/Target_Console.c"
    "${EXS_TARGET_DIR}/runtime/src/Target_Exit.c"
)
add_library(exs::target_runtime ALIAS exs_target_runtime)
target_include_directories(exs_target_runtime PUBLIC "${EXS_TARGET_DIR}/runtime/include")
target_link_libraries(exs_target_runtime PUBLIC exs_module_Common PRIVATE exs::strict_warnings)
target_link_options(exs_target_runtime INTERFACE "-T${EXS_TARGET_DIR}/runtime/mps2-an386.ld")
set_property(TARGET exs_target_runtime APPEND PROPERTY
    INTERFACE_LINK_DEPENDS "${EXS_TARGET_DIR}/runtime/mps2-an386.ld")

# ---- Target Description (read by the Config Generator) -----------------------
set(EXS_TARGET_DESCRIPTION "${EXS_TARGET_DIR}/target.star")

# ---- emulator ----------------------------------------------------------------
find_program(EXS_QEMU qemu-system-arm REQUIRED)
# -icount: emulated time follows the instructions executed (16 ns each), not the
# host clock, so a busy host cannot make timer ticks pile up: runs are
# deterministic. sleep=off skips idle time instead of waiting for it.
set(EXS_TARGET_EMULATOR
    ${EXS_QEMU} -M mps2-an386
    -display none -monitor none -serial stdio
    -semihosting-config enable=on,target=native
    -icount shift=4,sleep=off
)
