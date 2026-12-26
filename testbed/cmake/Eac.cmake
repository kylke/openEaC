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
# Without MODULE_TEST, an ECU Application (adr/0008): no test code, each CAN
# controller is a Bus Channel served on <build>/apps/<name>/<name>.canN.sock, and
# the emulator waits for a client on each before it starts; it runs until stopped.
# Builds <name>.elf for the current Target, plus:
#   run-<name>    run it in the emulator (console on the terminal)
#   <name>-debug  script next to the ELF: start the emulator paused and attach gdb
#   <name>-run    (ECU Application) script next to the ELF: run it in the emulator,
#                 console on stdout; what Black-box Tests start. Its paths are those
#                 of the build: the dev container's (/work/...) for a build in it,
#                 run then through tools/dev (its sockets appear at the matching
#                 host path); the host's for a Host Run (adr/0011).
#                 With --step it runs in Simulation time (adr/0013), one Step at a
#                 time, driven through the pipes <name>.step.in and <name>.step.out
#                 next to it (spec/step-protocol.md), which it creates if missing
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
    # A Module Test has no bus; an ECU Application's buses are Bus Channels (adr/0008).
    if(ARG_MODULE_TEST)
        set(emulator ${EAC_TARGET_EMULATOR})
    else()
        eac_target_ecu_emulator(emulator "${CMAKE_CURRENT_BINARY_DIR}/${name}")
        eac_target_step_emulator(step_emulator "${CMAKE_CURRENT_BINARY_DIR}/${name}.step")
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

    add_custom_target(run-${name}
        COMMAND ${emulator} -kernel "$<TARGET_FILE:${name}>"
        DEPENDS ${name}
        USES_TERMINAL
        COMMENT "Running ${name} on ${EAC_TARGET}")

    # Debug script: emulator paused with a gdb server, console output on the
    # terminal, gdb attached in the foreground. An ECU Application's emulator opens
    # the gdb server only once a client is connected to each Bus Channel.
    eac_shell_join(emulator_cmd ${emulator}) # a build path may hold a space
    if(ARG_MODULE_TEST)
        set(wait_for_gdb "")
    else()
        set(wait_for_gdb "echo \"${name}-debug: connect a client to each Bus Channel (${CMAKE_CURRENT_BINARY_DIR}/${name}.canN.sock); gdb attaches then\" >&2
until grep -qE ':04D2 [0-9A-F]+:0000 0A' /proc/net/tcp /proc/net/tcp6 2>/dev/null; do
    kill -0 $emu 2>/dev/null || exit 1
    sleep 0.2
done
")
    endif()
    file(GENERATE
        OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/${name}-debug"
        CONTENT "#!/bin/bash
# Generated by eac_add_application(): debug ${name} on ${EAC_TARGET}.
# Quit gdb to stop the emulator.
set -e
elf=\"$<TARGET_FILE:${name}>\"
${emulator_cmd} -S -gdb tcp::1234 -kernel \"$elf\" </dev/null &
emu=$!
trap 'kill $emu 2>/dev/null || true' EXIT
${wait_for_gdb}arm-none-eabi-gdb -q -ex 'target remote :1234' \"$elf\"
"
        FILE_PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE)

    if(NOT ARG_MODULE_TEST)
        eac_shell_join(step_emulator_cmd ${step_emulator})
        eac_shell_join(step_lock "${CMAKE_CURRENT_BINARY_DIR}/${name}.step.in")
        eac_shell_join(step_pipes "${CMAKE_CURRENT_BINARY_DIR}/${name}.step.in" "${CMAKE_CURRENT_BINARY_DIR}/${name}.step.out")
        file(GENERATE
            OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/${name}-run"
            CONTENT "#!/bin/sh
# Generated by eac_add_application(): run the ECU Application ${name} on ${EAC_TARGET}.
# Its Bus Channels are ${CMAKE_CURRENT_BINARY_DIR}/${name}.canN.sock.
# With --step it runs in Simulation time, driven through its pipes (spec/step-protocol.md):
# ${CMAKE_CURRENT_BINARY_DIR}/${name}.step.in and .step.out.
# Paths are those of the build: run it where it was configured (tools/dev for the dev container).
if [ \"$1\" = --step ]; then
    for pipe in ${step_pipes}; do
        [ -p \"$pipe\" ] || mkfifo \"$pipe\" || [ -p \"$pipe\" ] || exit 1
    done
    # The emulator inherits the lock and holds it until it ends: a second ECU on
    # these pipes would take the first one's messages.
    exec 9<>${step_lock}
    if ! flock -n 9; then
        echo \"${name}-run: already running in Simulation time (it holds ${name}.step.in)\" >&2
        exit 1
    fi
    exec ${step_emulator_cmd} -kernel \"$<TARGET_FILE:${name}>\"
elif [ $# -gt 0 ]; then
    echo \"${name}-run: unknown option $1 (--step: run in Simulation time)\" >&2
    exit 2
fi
exec ${emulator_cmd} -kernel \"$<TARGET_FILE:${name}>\"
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
