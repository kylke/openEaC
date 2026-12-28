# SPDX-License-Identifier: Apache-2.0
#
# Modules (adr/0004, adr/0005). A project includes this file once; it declares
# every Module under modules/ by including modules/<Name>/<Name>.cmake.
#
# A Module with a Module Generator (generator/module.star) is configured: it is
# built once per Application, together with that Application's
# generated/config/<Name>/, and so is a Module that depends on one (E2E on Crc).
# Any other Module is built once and shared.
#
# The project must provide, before building any Application:
#   eac::target_platform  Platform_Types.h for the Target's CPU (used by Common)
#   eac::integration      Integration Glue headers (memory mapping, SchM, tracing hooks)
#   eac::target_os        the Target's OS adaptation (see modules/Os/Os.cmake)
#   eac::target_can       the Target's CAN driver, for an Application with CanIf (see modules/CanIf/CanIf.cmake)
#   EAC_STRICT_WARNINGS   compile options for the project's own sources in a Module's library
#                         (the MCU Layer, the CAN driver)
#   eac_add_application() with MODULE_TEST, STANDS_IN_FOR and CAN_DRIVER, for the
#                         Module Tests (eac_add_module_tests() below)

include("${CMAKE_CURRENT_LIST_DIR}/module_toml.cmake")

set(EAC_MODULES_DIR "${CMAKE_CURRENT_LIST_DIR}")
set(EAC_DOMAINS_DIR "${CMAKE_CURRENT_LIST_DIR}/../domains")
cmake_path(NORMAL_PATH EAC_DOMAINS_DIR)

# Upstream code inside Modules: warnings shown, never errors (it is not ours to fix).
set(EAC_MODULE_UPSTREAM_OPTIONS -Wall -Wno-error)

# Config Generator: built by the target eac-config (part of every build), then
# run directly. Its cargo build tree is CARGO_TARGET_DIR (set by the dev
# container), or build/generator at the repository root; for a Host Run
# (EAC_HOST_RUN, adr/0011), build/host-generator, never shared with the dev
# container's: a binary built there may not run on the host. The Black-box Tests
# build in the same tree (testbed/blackbox/CMakeLists.txt).
set(EAC_GENERATOR_DIR "${EAC_MODULES_DIR}/../generator")
cmake_path(NORMAL_PATH EAC_GENERATOR_DIR)
if(EAC_HOST_RUN)
    set(EAC_GENERATOR_TARGET_DIR "${EAC_GENERATOR_DIR}/../build/host-generator")
    cmake_path(NORMAL_PATH EAC_GENERATOR_TARGET_DIR)
elseif(DEFINED ENV{CARGO_TARGET_DIR})
    set(EAC_GENERATOR_TARGET_DIR "$ENV{CARGO_TARGET_DIR}")
else()
    set(EAC_GENERATOR_TARGET_DIR "${EAC_GENERATOR_DIR}/../build/generator")
    cmake_path(NORMAL_PATH EAC_GENERATOR_TARGET_DIR)
endif()
set(EAC_CONFIG_GENERATOR "${EAC_GENERATOR_TARGET_DIR}/debug/eac-config")
find_program(EAC_CARGO cargo REQUIRED)
file(GLOB_RECURSE _eac_generator_sources CONFIGURE_DEPENDS "${EAC_GENERATOR_DIR}/src/*.rs")
add_custom_command(
    OUTPUT "${CMAKE_BINARY_DIR}/eac-config.stamp"
    COMMAND "${EAC_CARGO}" build --quiet --locked
        --manifest-path "${EAC_GENERATOR_DIR}/Cargo.toml" --target-dir "${EAC_GENERATOR_TARGET_DIR}"
    COMMAND "${EAC_CARGO}" test --no-run --quiet --locked
        --manifest-path "${EAC_GENERATOR_DIR}/Cargo.toml" --target-dir "${EAC_GENERATOR_TARGET_DIR}"
    COMMAND "${CMAKE_COMMAND}" -E touch "${CMAKE_BINARY_DIR}/eac-config.stamp"
    DEPENDS ${_eac_generator_sources} "${EAC_GENERATOR_DIR}/Cargo.toml" "${EAC_GENERATOR_DIR}/Cargo.lock"
    BYPRODUCTS "${EAC_CONFIG_GENERATOR}"
    USES_TERMINAL
    COMMENT "Building the Config Generator (eac-config)")
add_custom_target(eac-config ALL DEPENDS "${CMAKE_BINARY_DIR}/eac-config.stamp")

# eac_add_generator_unit_tests(): the Config Generator's own Rust tests (built with it).
function(eac_add_generator_unit_tests)
    add_test(NAME generator-unit-tests
        COMMAND "${EAC_CARGO}" test --quiet --locked
            --manifest-path "${EAC_GENERATOR_DIR}/Cargo.toml" --target-dir "${EAC_GENERATOR_TARGET_DIR}")
    set_tests_properties(generator-unit-tests PROPERTIES TIMEOUT 60 LABELS "generator")
endfunction()

# eac_module(<Name>
#     [SOURCES <file...>]    Module sources, relative to the Module directory (globs allowed)
#     [INCLUDES <dir...>]    public include directories, relative to the Module directory
#     [LINK <target...>]     project targets the Module needs (e.g. eac::integration)
# )
# Dependencies on other Modules come from module.toml:
#   depends = [...]  Modules always built and linked with this one
#   uses = [...]     Modules linked with this one only when the Application has them
#                    (e.g. PduR routes to Com and CanIf when they are there)
function(eac_module name)
    cmake_parse_arguments(ARG "" "" "SOURCES;INCLUDES;LINK" ${ARGN})
    set(dir "${EAC_MODULES_DIR}/${name}")

    # module.toml: `depends = ["A", "B"]` and `uses = [...]`, each on one line
    # (module_toml.cmake).
    eac_module_toml_list(depends "${dir}/module.toml" depends)
    eac_module_toml_list(uses "${dir}/module.toml" uses)

    set(sources "")
    foreach(pattern IN LISTS ARG_SOURCES)
        file(GLOB matched CONFIGURE_DEPENDS "${dir}/${pattern}")
        list(APPEND sources ${matched})
    endforeach()
    list(TRANSFORM ARG_INCLUDES PREPEND "${dir}/")

    set_property(GLOBAL APPEND PROPERTY EAC_MODULES ${name})
    set_property(GLOBAL PROPERTY EAC_MODULE_${name}_DIR "${dir}")
    set_property(GLOBAL PROPERTY EAC_MODULE_${name}_SOURCES "${sources}")
    set_property(GLOBAL PROPERTY EAC_MODULE_${name}_INCLUDES "${ARG_INCLUDES}")
    set_property(GLOBAL PROPERTY EAC_MODULE_${name}_LINK "${ARG_LINK}")
    set_property(GLOBAL PROPERTY EAC_MODULE_${name}_DEPENDS "${depends}")
    set_property(GLOBAL PROPERTY EAC_MODULE_${name}_USES "${uses}")
    if(EXISTS "${dir}/generator/module.star")
        set_property(GLOBAL PROPERTY EAC_MODULE_${name}_CONFIGURED TRUE)
    endif()
    _eac_module_per_application(per_application ${name})
    if(per_application)
        set_property(GLOBAL PROPERTY EAC_MODULE_${name}_PER_APPLICATION TRUE)
    else()
        # Shared: create it now, so the project can link it (e.g. Common from the Target).
        _eac_module_build(eac_module_${name} ${name} "" "")
    endif()
endfunction()

# _eac_module_per_application(<out-var> <name>): TRUE for a configured Module and for
# one that depends on such a Module. Read from the files: its depends may not be
# declared yet.
function(_eac_module_per_application out name)
    set(${out} FALSE PARENT_SCOPE)
    if(EXISTS "${EAC_MODULES_DIR}/${name}/generator/module.star")
        set(${out} TRUE PARENT_SCOPE)
        return()
    endif()
    eac_module_toml_list(depends "${EAC_MODULES_DIR}/${name}/module.toml" depends)
    foreach(dep IN LISTS depends)
        _eac_module_per_application(dep_per_application ${dep})
        if(dep_per_application)
            set(${out} TRUE PARENT_SCOPE)
            return()
        endif()
    endforeach()
endfunction()

# eac_module_closure(<out-var> <Name...>): the Modules and everything they depend on, sorted.
function(eac_module_closure out)
    set(todo ${ARGN})
    set(done "")
    while(todo)
        list(POP_FRONT todo name)
        if(name IN_LIST done)
            continue()
        endif()
        get_property(known GLOBAL PROPERTY EAC_MODULES)
        if(NOT name IN_LIST known)
            message(FATAL_ERROR "Unknown Module ${name} (no modules/${name}/${name}.cmake)")
        endif()
        list(APPEND done ${name})
        get_property(depends GLOBAL PROPERTY EAC_MODULE_${name}_DEPENDS)
        list(APPEND todo ${depends})
    endwhile()
    list(SORT done)
    set(${out} ${done} PARENT_SCOPE)
endfunction()

# eac_module_stands_in(<out-var> <app> <name>): TRUE when the Application's own code
# stands in for Module <name>: eac_add_application(STANDS_IN_FOR).
function(eac_module_stands_in out app name)
    get_property(stand_ins GLOBAL PROPERTY EAC_APPLICATION_${app}_STANDS_IN_FOR)
    if(name IN_LIST stand_ins)
        set(${out} TRUE PARENT_SCOPE)
    else()
        set(${out} FALSE PARENT_SCOPE)
    endif()
endfunction()

# Library of Module <name> for <app>: its own for a Module built per Application, else
# the shared one. A Module the Application stands in for is its headers and Config headers only.
function(_eac_module_library out app name config_dir)
    get_property(per_application GLOBAL PROPERTY EAC_MODULE_${name}_PER_APPLICATION)
    eac_module_stands_in(stood_in ${app} ${name})
    if(NOT per_application AND NOT stood_in)
        set(${out} eac_module_${name} PARENT_SCOPE)
        return()
    endif()
    set(${out} ${app}_${name} PARENT_SCOPE)
    if(NOT TARGET ${app}_${name})
        _eac_module_build(${app}_${name} ${name} ${app} "${config_dir}")
    endif()
endfunction()

# Creates library <lib> of Module <name>; with <app> and <config-dir> for one built
# per Application. A shared Module depends on shared Modules only (linked by name).
function(_eac_module_build lib name app config_dir)
    get_property(configured GLOBAL PROPERTY EAC_MODULE_${name}_CONFIGURED)
    get_property(dir GLOBAL PROPERTY EAC_MODULE_${name}_DIR)
    get_property(sources GLOBAL PROPERTY EAC_MODULE_${name}_SOURCES)
    get_property(includes GLOBAL PROPERTY EAC_MODULE_${name}_INCLUDES)
    get_property(link GLOBAL PROPERTY EAC_MODULE_${name}_LINK)
    get_property(depends GLOBAL PROPERTY EAC_MODULE_${name}_DEPENDS)
    set(stood_in FALSE)
    if(app)
        eac_module_stands_in(stood_in ${app} ${name})
    endif()
    if(stood_in)
        # The Application defines the functions: no Module or Config sources.
        set(sources "")
        list(APPEND includes "${config_dir}/${name}")
    elseif(configured)
        # Modules this one uses, among those the Application has.
        get_property(uses GLOBAL PROPERTY EAC_MODULE_${name}_USES)
        get_property(app_modules GLOBAL PROPERTY EAC_APPLICATION_${app}_MODULES)
        foreach(used IN LISTS uses)
            if(used IN_LIST app_modules)
                list(APPEND depends ${used})
            endif()
        endforeach()
        file(GLOB config_sources CONFIGURE_DEPENDS "${config_dir}/${name}/*.c")
        list(APPEND sources ${config_sources})
        list(APPEND includes "${config_dir}/${name}")
    endif()

    if(sources)
        # Shared Modules too are in every build, used by an Application or not: an
        # Upstream update that no longer compiles fails it.
        add_library(${lib} STATIC ${sources})
        set(scope PUBLIC)
        target_compile_options(${lib} PRIVATE ${EAC_MODULE_UPSTREAM_OPTIONS})
    else()
        add_library(${lib} INTERFACE)
        set(scope INTERFACE)
    endif()
    # A shadowed Upstream header in overrides/include wins (adr/0004).
    if(EXISTS "${dir}/overrides/include")
        target_include_directories(${lib} BEFORE ${scope} "${dir}/overrides/include")
    endif()
    target_include_directories(${lib} ${scope} ${includes})
    target_link_libraries(${lib} ${scope} ${link})
    foreach(dep IN LISTS depends)
        if(app)
            _eac_module_library(dep_lib ${app} ${dep} "${config_dir}")
        else()
            set(dep_lib eac_module_${dep})
        endif()
        target_link_libraries(${lib} ${scope} ${dep_lib})
    endforeach()

    # A Module can finish its library itself (e.g. Os adds the Target's Port).
    if(COMMAND eac_module_${name}_setup)
        cmake_language(CALL eac_module_${name}_setup ${lib} ${app})
    endif()
endfunction()

# eac_module_libraries(<out-var> <app> <config-dir> <Name...>)
# Libraries for the Modules an Application uses (and their dependencies).
function(eac_module_libraries out app config_dir)
    eac_module_closure(modules ${ARGN})
    set_property(GLOBAL PROPERTY EAC_APPLICATION_${app}_MODULES ${modules})
    set(libs "")
    foreach(name IN LISTS modules)
        _eac_module_library(lib ${app} ${name} "${config_dir}")
        list(APPEND libs ${lib})
    endforeach()
    set(${out} ${libs} PARENT_SCOPE)
endfunction()

# eac_module_generator_args(<out-var> <Name...>): --module arguments for the Config
# Generator: every configured Module among the Modules and their dependencies.
function(eac_module_generator_args out)
    eac_module_closure(modules ${ARGN})
    set(args "")
    foreach(name IN LISTS modules)
        get_property(configured GLOBAL PROPERTY EAC_MODULE_${name}_CONFIGURED)
        if(configured)
            get_property(dir GLOBAL PROPERTY EAC_MODULE_${name}_DIR)
            list(APPEND args --module "${dir}")
        endif()
    endforeach()
    set(${out} ${args} PARENT_SCOPE)
endfunction()

# eac_add_generator_tests(): the Config Generator's unit tests, and one test per
# Domain and per Module Generator with tests/*.star; with a rules.star, it also
# fails when one of its Rules no assert_fails makes fail (--covers, adr/0012).
function(eac_add_generator_tests)
    eac_add_generator_unit_tests()
    file(GLOB domain_dirs LIST_DIRECTORIES true "${EAC_DOMAINS_DIR}/*")
    foreach(dir IN LISTS domain_dirs)
        cmake_path(GET dir FILENAME name)
        set(covers "")
        if(EXISTS "${dir}/rules.star")
            set(covers --covers ${name})
        endif()
        _eac_add_generator_test(domain-${name}-tests "${dir}/tests" ${covers})
    endforeach()
    get_property(modules GLOBAL PROPERTY EAC_MODULES)
    foreach(name IN LISTS modules)
        get_property(dir GLOBAL PROPERTY EAC_MODULE_${name}_DIR)
        # The test sees the Modules it uses, and those its depends use, as in an
        # Application that has them: Validation runs the Rules of its depends
        # (adr/0012), e.g. PduR's, which needs Com and CanIf.
        _eac_module_closure_with_uses(full ${name})
        eac_module_generator_args(module_args ${full})
        set(covers "")
        if(EXISTS "${dir}/generator/rules.star")
            set(covers --covers ${name})
        endif()
        _eac_add_generator_test(generator-${name}-tests "${dir}/generator/tests" ${module_args} ${covers})
        # tests/alone/: the Module with its depends only, without the Modules it uses.
        eac_module_generator_args(alone_args ${name})
        _eac_add_generator_test(generator-${name}-alone-tests "${dir}/generator/tests/alone" ${alone_args})
    endforeach()
endfunction()

# _eac_module_closure_with_uses(<out-var> <Name...>): the Modules and their
# depends, and the Modules any of them uses, with theirs, until none is added.
function(_eac_module_closure_with_uses out)
    set(names ${ARGN})
    while(TRUE)
        eac_module_closure(closure ${names})
        set(more ${closure})
        foreach(m IN LISTS closure)
            get_property(uses GLOBAL PROPERTY EAC_MODULE_${m}_USES)
            list(APPEND more ${uses})
        endforeach()
        list(REMOVE_DUPLICATES more)
        list(LENGTH closure before)
        list(LENGTH more after)
        if(after EQUAL before)
            break()
        endif()
        set(names ${more})
    endwhile()
    set(${out} ${closure} PARENT_SCOPE)
endfunction()

# _eac_add_generator_test(<test-name> <tests-dir> <generator-args...>): runs every
# tests/*.star of the directory, if there is any.
function(_eac_add_generator_test test dir)
    file(GLOB tests CONFIGURE_DEPENDS "${dir}/*.star")
    if(tests)
        add_test(NAME ${test} COMMAND ${EAC_CONFIG_GENERATOR} test --domains "${EAC_DOMAINS_DIR}" ${ARGN} ${tests})
        set_tests_properties(${test} PROPERTIES TIMEOUT 60 LABELS "generator")
    endif()
endfunction()

# eac_add_module_tests(): every Module Test, modules/<Name>/tests/<test>/CMakeLists.txt,
# which calls eac_add_application(<module>-<test> ... MODULE_TEST); built under
# <build>/modules/<Name>/<test>/.
function(eac_add_module_tests)
    file(GLOB lists CONFIGURE_DEPENDS "${EAC_MODULES_DIR}/*/tests/*/CMakeLists.txt")
    foreach(list IN LISTS lists)
        cmake_path(GET list PARENT_PATH dir)
        cmake_path(RELATIVE_PATH dir BASE_DIRECTORY "${EAC_MODULES_DIR}" OUTPUT_VARIABLE relative)
        string(REPLACE "/tests/" "/" relative "${relative}")
        add_subdirectory("${dir}" "${CMAKE_BINARY_DIR}/modules/${relative}")
    endforeach()
endfunction()

# Declare every Module.
file(GLOB _eac_module_dirs LIST_DIRECTORIES true "${EAC_MODULES_DIR}/*")
foreach(_dir IN LISTS _eac_module_dirs)
    cmake_path(GET _dir FILENAME _name)
    if(EXISTS "${_dir}/${_name}.cmake")
        include("${_dir}/${_name}.cmake")
    endif()
endforeach()
