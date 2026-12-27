# SPDX-License-Identifier: Apache-2.0
#
# cansim-channel: the driver's Bus Channel code (src/CanSim_Channel.c) against the
# test vectors of spec/bus-channel.md, read from the spec at build time. It runs on
# the Target like a Module Test, but tests no Module: no Config, no OS.
# cansim-driver: the driver itself (src/CanSim.c), its controller states and its
# queue, with the test (driver/) playing the OS and CanIf; no bus side.
# cansim-step: the driver's step protocol code (src/CanSim_Step.c) against the test
# vectors of spec/step-protocol.md, as cansim-channel does.
# door-step: the Door ECU Application in Simulation time, driven through its pipes
# by a small clock side in Python (step/door.py), without the Network Simulator.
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
    "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim.c" "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Channel.c"
    "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Step.c")
set_target_properties(cansim-driver PROPERTIES SUFFIX ".elf")
target_include_directories(cansim-driver PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/driver" "${EAC_TARGET_DIR}/mcal/CanSim/src")
target_link_libraries(cansim-driver PRIVATE
    eac::target_can eac::module_test eac::target_runtime eac_module_Common eac::strict_warnings)
eac_add_test(NAME cansim-driver NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND ${EAC_TARGET_EMULATOR} -kernel "$<TARGET_FILE:cansim-driver>")
set_tests_properties(cansim-driver PROPERTIES TIMEOUT 10 LABELS "target;${EAC_TARGET}")

set(step_spec "${PROJECT_SOURCE_DIR}/../spec/step-protocol.md")
set(step_vectors "${CMAKE_CURRENT_BINARY_DIR}/include/CanSim_StepVectors.h")
add_custom_command(OUTPUT "${step_vectors}"
    COMMAND Python3::Interpreter "${CMAKE_CURRENT_SOURCE_DIR}/step/vectors.py" "${step_spec}" "${step_vectors}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/step/vectors.py" "${CMAKE_CURRENT_SOURCE_DIR}/vectors.py" "${step_spec}"
    COMMENT "Reading the test vectors of spec/step-protocol.md")

add_executable(cansim-step step/test.c "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Channel.c"
    "${EAC_TARGET_DIR}/mcal/CanSim/src/CanSim_Step.c" "${step_vectors}")
set_target_properties(cansim-step PROPERTIES SUFFIX ".elf")
target_include_directories(cansim-step PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/step" "${CMAKE_CURRENT_BINARY_DIR}/include" "${EAC_TARGET_DIR}/mcal/CanSim/src")
target_link_libraries(cansim-step PRIVATE eac::module_test eac::target_runtime eac_module_Common eac::strict_warnings)
eac_add_test(NAME cansim-step NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND ${EAC_TARGET_EMULATOR} -kernel "$<TARGET_FILE:cansim-step>")
set_tests_properties(cansim-step PROPERTIES TIMEOUT 10 LABELS "target;${EAC_TARGET}")

eac_add_test(NAME door-step NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND Python3::Interpreter "${CMAKE_CURRENT_SOURCE_DIR}/step/door.py" "$<TARGET_FILE_DIR:door>")
# The Black-box Tests run the Door on the same pipes.
set_tests_properties(door-step PROPERTIES TIMEOUT 60 RESOURCE_LOCK door-pipes LABELS "target;${EAC_TARGET}")
