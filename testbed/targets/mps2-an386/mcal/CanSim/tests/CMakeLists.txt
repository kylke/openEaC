# SPDX-License-Identifier: Apache-2.0
#
# cansim-channel: the driver's Bus Channel code (src/CanSim_Channel.c) against the
# test vectors of spec/bus-channel.md, read from the spec at build time. It runs on
# the Target like a Module Test, but tests no Module: no Config, no OS.
# cansim-driver: the driver itself (src/CanSim.c), its controller states and its
# queue, with the test (driver/) playing the OS and CanIf; no bus side.
set(spec "${PROJECT_SOURCE_DIR}/../spec/bus-channel.md")
set(vectors "${CMAKE_CURRENT_BINARY_DIR}/include/CanSim_Vectors.h")
add_custom_command(OUTPUT "${vectors}"
    COMMAND Python3::Interpreter "${CMAKE_CURRENT_SOURCE_DIR}/vectors.py" "${spec}" "${vectors}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/vectors.py" "${spec}"
    COMMENT "Reading the test vectors of spec/bus-channel.md")

add_executable(cansim-channel test.c "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Channel.c" "${vectors}")
set_target_properties(cansim-channel PROPERTIES SUFFIX ".elf")
target_include_directories(cansim-channel PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/include" "${EAC_TARGET_DIR}/mcal/CanSim/src")
target_link_libraries(cansim-channel PRIVATE eac::module_test eac::target_runtime eac_module_Common eac::strict_warnings)
eac_add_test(NAME cansim-channel NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND ${EAC_TARGET_EMULATOR} -kernel "$<TARGET_FILE:cansim-channel>")
set_tests_properties(cansim-channel PROPERTIES TIMEOUT 10 LABELS "target;${EAC_TARGET}")

add_executable(cansim-driver driver/test.c
    "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim.c" "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Channel.c")
set_target_properties(cansim-driver PROPERTIES SUFFIX ".elf")
target_include_directories(cansim-driver PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/driver" "${EAC_TARGET_DIR}/mcal/CanSim/src")
target_link_libraries(cansim-driver PRIVATE
    eac::target_can eac::module_test eac::target_runtime eac_module_Common eac::strict_warnings)
eac_add_test(NAME cansim-driver NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND ${EAC_TARGET_EMULATOR} -kernel "$<TARGET_FILE:cansim-driver>")
set_tests_properties(cansim-driver PROPERTIES TIMEOUT 10 LABELS "target;${EAC_TARGET}")
