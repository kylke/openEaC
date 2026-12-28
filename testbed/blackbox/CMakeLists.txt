# SPDX-License-Identifier: Apache-2.0
#
# Black-box Tests (adr/0008): Rust integration tests (tests/) that run the ECU
# Applications through their <app>-run scripts, in simulation time, and see only
# their buses and console, through the Network Simulator's library (netsim-core, the
# tools/netsim submodule).
#
# Built with every build, as the Config Generator's tests are (modules.cmake): a
# cold build compiles about 200 crates, longer than the test's TIMEOUT. They
# share the Config Generator's cargo build tree (EAC_GENERATOR_TARGET_DIR), so the
# crates both use (starlark, at the same version) are compiled once; cargo locks
# the tree, so the two builds take turns. ctest then only runs them.
file(GLOB_RECURSE _eac_blackbox_sources CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/src/*.rs" "${CMAKE_CURRENT_SOURCE_DIR}/tests/*.rs"
    "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/netsim/rust/netsim-core/src/*.rs")
set(_eac_blackbox_cargo
    --locked --manifest-path "${CMAKE_CURRENT_SOURCE_DIR}/Cargo.toml" --target-dir "${EAC_GENERATOR_TARGET_DIR}")
add_custom_command(
    OUTPUT "${CMAKE_BINARY_DIR}/blackbox.stamp"
    COMMAND "${EAC_CARGO}" test --no-run --quiet ${_eac_blackbox_cargo}
    COMMAND "${CMAKE_COMMAND}" -E touch "${CMAKE_BINARY_DIR}/blackbox.stamp"
    DEPENDS ${_eac_blackbox_sources} "${CMAKE_CURRENT_SOURCE_DIR}/Cargo.toml" "${CMAKE_CURRENT_SOURCE_DIR}/Cargo.lock"
        "${CMAKE_CURRENT_SOURCE_DIR}/../../tools/netsim/rust/netsim-core/Cargo.toml"
    USES_TERMINAL
    COMMENT "Building the Black-box Tests")
add_custom_target(eac-blackbox ALL DEPENDS "${CMAKE_BINARY_DIR}/blackbox.stamp")
# Not at the same time as eac-config: both hold the cargo build tree's lock.
add_dependencies(eac-blackbox eac-config)

# The tests run one ECU Application at a time by themselves.
eac_add_test(NAME blackbox NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND "${EAC_CARGO}" test --quiet ${_eac_blackbox_cargo})
set_tests_properties(blackbox PROPERTIES
    LABELS "blackbox;${EAC_TARGET}"
    TIMEOUT 120
    RESOURCE_LOCK door-pipes # door-step and door-gdb run the Door on the same ones
    ENVIRONMENT "EAC_TESTBED_DIR=${PROJECT_SOURCE_DIR};EAC_APPS_DIR=${PROJECT_BINARY_DIR}/apps")

# The Door's tests again, on the Door with the Config of a release (apps/door-release).
eac_add_test(NAME blackbox-door-release NEEDS ${EAC_TARGET_EMULATOR_TOOL}
    COMMAND "${EAC_CARGO}" test --quiet ${_eac_blackbox_cargo} --test door)
set_tests_properties(blackbox-door-release PROPERTIES
    LABELS "blackbox;${EAC_TARGET}"
    TIMEOUT 120
    ENVIRONMENT "EAC_TESTBED_DIR=${PROJECT_SOURCE_DIR};EAC_APPS_DIR=${PROJECT_BINARY_DIR}/apps;EAC_DOOR=door-release")
