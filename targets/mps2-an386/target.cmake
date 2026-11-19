# SPDX-License-Identifier: Apache-2.0
#
# Target: QEMU mps2-an386 (Arm MPS2 board, AN386 image, Cortex-M4, single core).
#
# A Target provides:
#   exs::target_os       OS adaptation for xmen_add_os(): Upstream Port + MCU Layer
#   exs::target_runtime  startup, linker script, console and exit (Target.h)
#   EXS_TARGET_EMULATOR  command line that runs an ELF when followed by -kernel <elf>

set(EXS_TARGET_DIR "${CMAKE_CURRENT_LIST_DIR}")
set(EXS_PORT_DIR "${XMEN_RTOS}/Portable/Processor/ARMV7/CortexM")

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

# ---- AUTOSAR platform types --------------------------------------------------
add_library(exs_target_platform INTERFACE)
target_include_directories(exs_target_platform INTERFACE "${EXS_TARGET_DIR}/platform/include")
target_link_libraries(exs_target_platform INTERFACE xmen::common)

# ---- OS adaptation: Upstream Cortex-M Port + our MCU Layer -----------------
add_library(exs_target_os INTERFACE)
add_library(exs::target_os ALIAS exs_target_os)
target_include_directories(exs_target_os INTERFACE
    "${EXS_TARGET_DIR}/mcu/include"
    "${EXS_PORT_DIR}/inc"
    "${EXS_PORT_DIR}/inc/gcc"
)
target_link_libraries(exs_target_os INTERFACE exs_target_platform)
file(GLOB port_sources CONFIGURE_DEPENDS "${EXS_PORT_DIR}/src/*.c")
file(GLOB mcu_sources CONFIGURE_DEPENDS "${EXS_TARGET_DIR}/mcu/src/*.c")
set_source_files_properties("${EXS_PORT_DIR}/src/gcc/Os_Arch_Context.s" PROPERTIES LANGUAGE ASM)
set_target_properties(exs_target_os PROPERTIES
    EXS_OS_SOURCES "${port_sources};${EXS_PORT_DIR}/src/gcc/Os_Arch_Context.s"
    EXS_OS_OWN_SOURCES "${mcu_sources}"
)

# ---- runtime: startup, console, exit -----------------------------------------
add_library(exs_target_runtime OBJECT
    "${EXS_TARGET_DIR}/runtime/src/Target_Startup.c"
    "${EXS_TARGET_DIR}/runtime/src/Target_Console.c"
    "${EXS_TARGET_DIR}/runtime/src/Target_Exit.c"
)
add_library(exs::target_runtime ALIAS exs_target_runtime)
target_include_directories(exs_target_runtime PUBLIC "${EXS_TARGET_DIR}/runtime/include")
target_link_libraries(exs_target_runtime PUBLIC exs_target_platform PRIVATE exs::strict_warnings)
target_link_options(exs_target_runtime INTERFACE "-T${EXS_TARGET_DIR}/runtime/mps2-an386.ld")
set_property(TARGET exs_target_runtime APPEND PROPERTY
    INTERFACE_LINK_DEPENDS "${EXS_TARGET_DIR}/runtime/mps2-an386.ld")

# ---- Target Description (read by the Config Generator) -----------------------
set(EXS_TARGET_DESCRIPTION "${EXS_TARGET_DIR}/target.star")

# ---- emulator ----------------------------------------------------------------
find_program(EXS_QEMU qemu-system-arm REQUIRED)
set(EXS_TARGET_EMULATOR
    ${EXS_QEMU} -M mps2-an386
    -display none -monitor none -serial stdio
    -semihosting-config enable=on,target=native
)
