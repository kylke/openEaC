# SPDX-License-Identifier: Apache-2.0
#
# Test Bed build settings and the Application helper.

include("${CMAKE_CURRENT_LIST_DIR}/Shell.cmake")

# Warning settings: our code is strict, Upstream code only reports.
set(EAC_STRICT_WARNINGS -Wall -Wextra -Werror)

add_library(eac_strict_warnings INTERFACE)
add_library(eac::strict_warnings ALIAS eac_strict_warnings)
target_compile_options(eac_strict_warnings INTERFACE ${EAC_STRICT_WARNINGS})

# Integration Glue Upstream expects from the project (memory mapping, SchM, tracing, Ioc.h).
add_library(eac_integration INTERFACE)
add_library(eac::integration ALIAS eac_integration)
target_include_directories(eac_integration INTERFACE "${PROJECT_SOURCE_DIR}/integration/include")

# eac_add_target_test(<name>
#     SOURCES <src...>        C sources (strict warnings)
#     [INCLUDES <dir...>]     their include directories
#     [LIBRARIES <lib...>]    extra libraries (e.g. eac::module_test)
#     [LABEL <label>]         the test's label (default target)
#     [EXPECT <file>]         what the run must do, for cmake/expect-console.cmake
#                             (default: exit with status 0)
# )
# A test that runs on the Target but tests no Module: no Config, no OS. Builds
# <name>.elf and registers the test <name>.
function(eac_add_target_test name)
    cmake_parse_arguments(ARG "" "LABEL;EXPECT" "SOURCES;INCLUDES;LIBRARIES" ${ARGN})
    if(NOT ARG_LABEL)
        set(ARG_LABEL target)
    endif()
    add_executable(${name} ${ARG_SOURCES})
    set_target_properties(${name} PROPERTIES SUFFIX ".elf")
    target_include_directories(${name} PRIVATE ${ARG_INCLUDES})
    target_link_libraries(${name} PRIVATE
        ${ARG_LIBRARIES} eac::target_runtime eac_module_Common eac::strict_warnings)
    set(run ${EAC_TARGET_EMULATOR} -kernel "$<TARGET_FILE:${name}>")
    if(ARG_EXPECT)
        cmake_path(ABSOLUTE_PATH ARG_EXPECT BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}")
        set(run "${CMAKE_COMMAND}" "-DEXPECT=${ARG_EXPECT}" -P "${PROJECT_SOURCE_DIR}/cmake/expect-console.cmake" -- ${run})
    endif()
    eac_add_test(NAME ${name} NEEDS ${EAC_TARGET_EMULATOR_TOOL} COMMAND ${run})
    set_tests_properties(${name} PROPERTIES TIMEOUT 10 LABELS "${ARG_LABEL};${EAC_TARGET}")
endfunction()

# eac_add_application(<name>
#     SOURCES <src...>        Application code (strict warnings)
#     MODULES <Name...>       Modules the Application uses (their dependencies come along)
#     [CONFIG_SOURCE <file>]  Config Source; the Config is generated/config/<Module>/ next to it.
#                             Adds config-<name> (regenerate) and config-<name>-up-to-date (test)
#     [LIBRARIES <lib...>]    extra libraries (e.g. eac::module_test)
#     [MODULE_TEST]           a Module Test (adr/0010): its checks run inside the ELF, it has
#                             no bus, and it is registered as a ctest test that passes
#                             when the run exits 0
#     [STANDS_IN_FOR <Name...>]  (Module Test) Modules among MODULES whose place the test
#                             code takes: still configured, their headers and Config
#                             headers used, their sources not built
#     [CAN_DRIVER <target>]   (Module Test) the CAN driver CanIf uses instead of the
#                             Target's (Can.h), when the test plays it
#     [TIMEOUT <seconds>]     Module Test timeout (default 10)
# )
# Without MODULE_TEST, an ECU Application (adr/0008): no test code, its buses are
# outside the emulator. It runs in Simulation time (adr/0013), one Step at a time,
# driven through the pipes <name>.step.in and <name>.step.out next to its ELF
# (spec/step-protocol.md): it stands still until a program on them says to run, and
# runs until stopped. While it stands still, only SIGKILL ends it, not Ctrl-C.
# Builds <name>.elf for the current Target, plus:
#   run-<name>    run it in the emulator (console on the terminal)
#   <name>-debug  script next to the ELF: start the emulator paused and attach gdb, on
#                 TCP port 1234 (EAC_GDB_PORT to choose another)
#   <name>-run    (ECU Application) script next to the ELF: run it in the emulator,
#                 console on stdout; what the Network Simulator and the Black-box
#                 Tests start. It creates the pipes if missing, and refuses a second
#                 ECU on them. Its paths are those of the build: the dev container's
#                 (/work/...) for a build in it, run then through tools/dev (the
#                 pipes appear at the matching host path); the host's for a Host Run
#                 (adr/0011).
function(eac_add_application name)
    cmake_parse_arguments(ARG "MODULE_TEST" "CONFIG_SOURCE;TIMEOUT;CAN_DRIVER" "SOURCES;MODULES;LIBRARIES;STANDS_IN_FOR" ${ARGN})
    if(NOT ARG_MODULES)
        message(FATAL_ERROR "eac_add_application(${name}): MODULES is required")
    endif()
    if(NOT ARG_MODULE_TEST AND (ARG_STANDS_IN_FOR OR ARG_CAN_DRIVER))
        message(FATAL_ERROR "eac_add_application(${name}): STANDS_IN_FOR and CAN_DRIVER are for Module Tests; an ECU Application has no test code (adr/0008)")
    endif()
    foreach(stand_in IN LISTS ARG_STANDS_IN_FOR)
        if(NOT stand_in IN_LIST ARG_MODULES)
            message(FATAL_ERROR "eac_add_application(${name}): STANDS_IN_FOR ${stand_in}, which is not among its MODULES")
        endif()
    endforeach()
    if(NOT ARG_TIMEOUT)
        set(ARG_TIMEOUT 10)
    endif()
    set(config_dir "${CMAKE_CURRENT_SOURCE_DIR}/generated/config")

    # Generated Config: committed, regenerated on request, checked by a test.
    if(ARG_CONFIG_SOURCE)
        cmake_path(ABSOLUTE_PATH ARG_CONFIG_SOURCE BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}")
        eac_module_generator_args(module_args ${ARG_MODULES})
        set(kind "")
        if(ARG_MODULE_TEST)
            set(kind --module-test)
        endif()
        set(generate ${EAC_CONFIG_GENERATOR} generate
            --domains "${EAC_DOMAINS_DIR}" ${module_args}
            --target "${EAC_TARGET_DESCRIPTION}" ${kind} "${ARG_CONFIG_SOURCE}" "${config_dir}")
        add_custom_target(config-${name}
            COMMAND ${generate}
            USES_TERMINAL
            COMMENT "Generating the ${name} Config from ${ARG_CONFIG_SOURCE}")
        add_dependencies(config-${name} eac-config)
        add_test(NAME config-${name}-up-to-date COMMAND ${generate} --check)
        set_tests_properties(config-${name}-up-to-date PROPERTIES TIMEOUT 60 LABELS "config")
    endif()

    set_property(GLOBAL PROPERTY EAC_APPLICATION_${name}_MODULE_TEST ${ARG_MODULE_TEST})
    set_property(GLOBAL PROPERTY EAC_APPLICATION_${name}_STANDS_IN_FOR ${ARG_STANDS_IN_FOR})
    set_property(GLOBAL PROPERTY EAC_APPLICATION_${name}_CAN_DRIVER ${ARG_CAN_DRIVER})
    if(ARG_MODULE_TEST)
        set(emulator ${EAC_TARGET_EMULATOR})
    else()
        eac_target_ecu_emulator(emulator "${CMAKE_CURRENT_BINARY_DIR}/${name}.step")
    endif()

    eac_module_libraries(module_libs ${name} "${config_dir}" ${ARG_MODULES})

    add_executable(${name} ${ARG_SOURCES})
    set_target_properties(${name} PROPERTIES SUFFIX ".elf")
    target_link_libraries(${name} PRIVATE
        ${module_libs}
        eac::target_runtime
        ${ARG_LIBRARIES}
        eac::strict_warnings
    )
    target_link_options(${name} PRIVATE "-Wl,-Map=$<TARGET_FILE_DIR:${name}>/${name}.map")
    add_custom_command(TARGET ${name} POST_BUILD
        COMMAND ${CMAKE_SIZE} "$<TARGET_FILE:${name}>"
        VERBATIM)

    if(ARG_MODULE_TEST)
        set(run ${emulator} -kernel "$<TARGET_FILE:${name}>")
    else()
        set(run "${CMAKE_CURRENT_BINARY_DIR}/${name}-run")
    endif()
    add_custom_target(run-${name}
        COMMAND ${run}
        DEPENDS ${name}
        USES_TERMINAL
        COMMENT "Running ${name} on ${EAC_TARGET}")

    eac_shell_join(emulator_cmd ${emulator}) # a build path may hold a space
    if(ARG_MODULE_TEST)
        set(open_pipes "")
    else()
        # What both scripts do before they start the emulator.
        eac_shell_join(step_in "${CMAKE_CURRENT_BINARY_DIR}/${name}.step.in")
        eac_shell_join(step_pipes "${CMAKE_CURRENT_BINARY_DIR}/${name}.step.in" "${CMAKE_CURRENT_BINARY_DIR}/${name}.step.out")
        set(open_pipes "for pipe in ${step_pipes}; do
    [ -p \"$pipe\" ] || mkfifo \"$pipe\" || [ -p \"$pipe\" ] || exit 1
done
# The emulator inherits the lock and holds it until it ends: a second ECU on
# these pipes would take the first one's messages.
exec 9<>${step_in}
if ! flock -n 9; then
    echo \"\${0##*/}: ${name} already runs (it holds ${name}.step.in)\" >&2
    exit 1
fi
")
    endif()

    # Debug script: emulator paused with a gdb server, console output on the
    # terminal, gdb attached in the foreground. An ECU that stands still does not see
    # SIGTERM: SIGKILL ends it.
    file(GENERATE
        OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/${name}-debug"
        CONTENT "#!/bin/bash
# Generated by eac_add_application(): debug ${name} on ${EAC_TARGET}.
# Quit gdb to stop the emulator.
set -e
port=\"\${EAC_GDB_PORT:-1234}\"
elf=\"$<TARGET_FILE:${name}>\"
${open_pipes}${emulator_cmd} -S -gdb \"tcp::$port\" -kernel \"$elf\" </dev/null &
emu=$!
trap 'kill -KILL $emu 2>/dev/null || true' EXIT
arm-none-eabi-gdb -q -ex \"target remote :$port\" \"$elf\"
"
        FILE_PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

    if(NOT ARG_MODULE_TEST)
        file(GENERATE
            OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/${name}-run"
            CONTENT "#!/bin/sh
# Generated by eac_add_application(): run the ECU Application ${name} on ${EAC_TARGET},
# one Step at a time, driven through its pipes (spec/step-protocol.md):
# ${CMAKE_CURRENT_BINARY_DIR}/${name}.step.in and .step.out.
# Paths are those of the build: run it where it was configured (tools/dev for the dev container).
if [ $# -gt 0 ]; then
    echo \"${name}-run: unknown argument $1\" >&2
    exit 2
fi
${open_pipes}exec ${emulator_cmd} -kernel \"$<TARGET_FILE:${name}>\"
"
            FILE_PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)
    endif()

    if(ARG_MODULE_TEST)
        eac_add_test(NAME ${name} NEEDS ${EAC_TARGET_EMULATOR_TOOL}
            COMMAND ${EAC_TARGET_EMULATOR} -kernel "$<TARGET_FILE:${name}>")
        set_tests_properties(${name} PROPERTIES
            TIMEOUT ${ARG_TIMEOUT}
            LABELS "module-test;${EAC_TARGET}")
    endif()
endfunction()
