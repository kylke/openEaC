# SPDX-License-Identifier: Apache-2.0
#
# cansim-step: the driver's step protocol code (src/CanSim_Step.c) against the test
# vectors of spec/step-protocol.md, read from the spec at build time. It runs on
# the Target like a Module Test, but tests no Module: no Config, no OS.
# cansim-driver: the driver itself (src/CanSim.c), its controller states and its
# queue, with the test (driver/) playing the OS, CanIf and the clock side.
# door-step: the Door ECU Application, driven through its pipes by a small clock
# side in Python (step/door.py), without the Network Simulator.
# door-gdb: the Door under gdb, without a terminal (step/gdb.py).
set(cansim "${EAC_TARGET_DIR}/mcal/CanSim/src")

eac_add_target_test(cansim-driver
    SOURCES driver/test.c "${cansim}/CanSim.c" "${cansim}/CanSim_Step.c"
    INCLUDES "${CMAKE_CURRENT_SOURCE_DIR}/driver" "${cansim}"
    LIBRARIES eac::target_can eac::module_test)
# The test's own host functions take the place of the runtime's (Target_Host.h).
target_link_options(cansim-driver PRIVATE
    "-Wl,--wrap=Target_HostCommandLine,--wrap=Target_HostOpen,--wrap=Target_HostRead,--wrap=Target_HostWrite")

set(step_spec "${PROJECT_SOURCE_DIR}/../spec/step-protocol.md")
set(step_vectors "${CMAKE_CURRENT_BINARY_DIR}/include/CanSim_StepVectors.h")
add_custom_command(OUTPUT "${step_vectors}"
    COMMAND Python3::Interpreter "${CMAKE_CURRENT_SOURCE_DIR}/step/vectors.py" "${step_spec}" "${step_vectors}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/step/vectors.py" "${step_spec}"
    COMMENT "Reading the test vectors of spec/step-protocol.md")

eac_add_target_test(cansim-step
    SOURCES step/test.c "${cansim}/CanSim_Step.c" "${step_vectors}"
    INCLUDES "${CMAKE_CURRENT_SOURCE_DIR}/step" "${CMAKE_CURRENT_BINARY_DIR}/include" "${cansim}"
    LIBRARIES eac::module_test)

eac_add_test(NAME door-step NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND Python3::Interpreter "${CMAKE_CURRENT_SOURCE_DIR}/step/door.py" "$<TARGET_FILE_DIR:door>")
# The Black-box Tests run the Door on the same pipes.
set_tests_properties(door-step PROPERTIES TIMEOUT 60 RESOURCE_LOCK door-pipes LABELS "target;${EAC_TARGET}")

eac_find_tool(EAC_GDB arm-none-eabi-gdb NEEDED_BY "the test door-gdb")
eac_add_test(NAME door-gdb NEEDS ${EAC_TARGET_EMULATOR_TOOL} EAC_GDB
    COMMAND Python3::Interpreter "${CMAKE_CURRENT_SOURCE_DIR}/step/gdb.py" "$<TARGET_FILE_DIR:door>")
set_tests_properties(door-gdb PROPERTIES TIMEOUT 60 RESOURCE_LOCK door-pipes LABELS "target;${EAC_TARGET}")
