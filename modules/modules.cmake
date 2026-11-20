# SPDX-License-Identifier: Apache-2.0
#
# Modules (adr/0004, adr/0005). A project includes this file once; it declares
# every Module under modules/ by including modules/<Name>/<Name>.cmake.
#
# A Module with a Module Generator (generator/module.star) is configured: it is
# built once per Application, together with that Application's
# generated/config/<Name>/. A Module without one is built once and shared.
#
# The project must provide, before building any Application:
#   exs::target_platform  Platform_Types.h for the Target's CPU (used by Common)
#   exs::integration      Integration Glue headers (memory mapping, SchM, tracing hooks)
#   exs::target_os        the Target's OS adaptation (see modules/Os/Os.cmake)
#   exs::target_can       the Target's CAN driver, for an Application with CanIf (see modules/CanIf/CanIf.cmake)

set(EXS_MODULES_DIR "${CMAKE_CURRENT_LIST_DIR}")
set(EXS_DOMAINS_DIR "${CMAKE_CURRENT_LIST_DIR}/../domains")
cmake_path(NORMAL_PATH EXS_DOMAINS_DIR)

# Upstream code inside Modules: warnings shown, never errors (it is not ours to fix).
set(EXS_MODULE_UPSTREAM_OPTIONS -Wall -Wno-error)

# Config Generator, run through cargo so it is rebuilt when changed.
set(EXS_CONFIG_GENERATOR cargo run --quiet --manifest-path "${EXS_MODULES_DIR}/../generator/Cargo.toml" --)

# exs_module(<Name>
#     [SOURCES <file...>]    Module sources, relative to the Module directory (globs allowed)
#     [INCLUDES <dir...>]    public include directories, relative to the Module directory
#     [LINK <target...>]     project targets the Module needs (e.g. exs::integration)
# )
# Dependencies on other Modules come from module.toml:
#   depends = [...]  Modules always built and linked with this one
#   uses = [...]     Modules linked with this one only when the Application has them
#                    (e.g. PduR routes to Com and CanIf when they are there)
function(exs_module name)
    cmake_parse_arguments(ARG "" "" "SOURCES;INCLUDES;LINK" ${ARGN})
    set(dir "${EXS_MODULES_DIR}/${name}")

    # module.toml: `depends = ["A", "B"]` on one line.
    file(STRINGS "${dir}/module.toml" depends_line REGEX "^depends[ ]*=")
    string(REGEX MATCHALL "\"[A-Za-z0-9_]+\"" depends "${depends_line}")
    string(REPLACE "\"" "" depends "${depends}")
    file(STRINGS "${dir}/module.toml" uses_line REGEX "^uses[ ]*=")
    string(REGEX MATCHALL "\"[A-Za-z0-9_]+\"" uses "${uses_line}")
    string(REPLACE "\"" "" uses "${uses}")

    set(sources "")
    foreach(pattern IN LISTS ARG_SOURCES)
        file(GLOB matched CONFIGURE_DEPENDS "${dir}/${pattern}")
        list(APPEND sources ${matched})
    endforeach()
    list(TRANSFORM ARG_INCLUDES PREPEND "${dir}/")

    set_property(GLOBAL APPEND PROPERTY EXS_MODULES ${name})
    set_property(GLOBAL PROPERTY EXS_MODULE_${name}_DIR "${dir}")
    set_property(GLOBAL PROPERTY EXS_MODULE_${name}_SOURCES "${sources}")
    set_property(GLOBAL PROPERTY EXS_MODULE_${name}_INCLUDES "${ARG_INCLUDES}")
    set_property(GLOBAL PROPERTY EXS_MODULE_${name}_LINK "${ARG_LINK}")
    set_property(GLOBAL PROPERTY EXS_MODULE_${name}_DEPENDS "${depends}")
    set_property(GLOBAL PROPERTY EXS_MODULE_${name}_USES "${uses}")
    if(EXISTS "${dir}/generator/module.star")
        set_property(GLOBAL PROPERTY EXS_MODULE_${name}_CONFIGURED TRUE)
    else()
        # Shared: create it now, so the project can link it (e.g. Common from the Target).
        _exs_module_build(exs_module_${name} ${name} "" "")
    endif()
endfunction()

# exs_module_closure(<out-var> <Name...>): the Modules and everything they depend on, sorted.
function(exs_module_closure out)
    set(todo ${ARGN})
    set(done "")
    while(todo)
        list(POP_FRONT todo name)
        if(name IN_LIST done)
            continue()
        endif()
        get_property(known GLOBAL PROPERTY EXS_MODULES)
        if(NOT name IN_LIST known)
            message(FATAL_ERROR "Unknown Module ${name} (no modules/${name}/${name}.cmake)")
        endif()
        list(APPEND done ${name})
        get_property(depends GLOBAL PROPERTY EXS_MODULE_${name}_DEPENDS)
        list(APPEND todo ${depends})
    endwhile()
    list(SORT done)
    set(${out} ${done} PARENT_SCOPE)
endfunction()

# Library of Module <name> for <app>: its own for a configured Module, else the shared one.
function(_exs_module_library out app name config_dir)
    get_property(configured GLOBAL PROPERTY EXS_MODULE_${name}_CONFIGURED)
    if(NOT configured)
        set(${out} exs_module_${name} PARENT_SCOPE)
        return()
    endif()
    set(${out} ${app}_${name} PARENT_SCOPE)
    if(NOT TARGET ${app}_${name})
        _exs_module_build(${app}_${name} ${name} ${app} "${config_dir}")
    endif()
endfunction()

# Creates library <lib> of Module <name>; with <app> and <config-dir> for a configured
# Module. A shared Module may only depend on shared Modules (linked by name).
function(_exs_module_build lib name app config_dir)
    get_property(configured GLOBAL PROPERTY EXS_MODULE_${name}_CONFIGURED)
    get_property(dir GLOBAL PROPERTY EXS_MODULE_${name}_DIR)
    get_property(sources GLOBAL PROPERTY EXS_MODULE_${name}_SOURCES)
    get_property(includes GLOBAL PROPERTY EXS_MODULE_${name}_INCLUDES)
    get_property(link GLOBAL PROPERTY EXS_MODULE_${name}_LINK)
    get_property(depends GLOBAL PROPERTY EXS_MODULE_${name}_DEPENDS)
    if(configured)
        # Modules this one uses, among those the Application has.
        get_property(uses GLOBAL PROPERTY EXS_MODULE_${name}_USES)
        get_property(app_modules GLOBAL PROPERTY EXS_APPLICATION_${app}_MODULES)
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
        if(configured)
            add_library(${lib} STATIC ${sources})
        else()
            # Shared Modules are built only when an Application uses them.
            add_library(${lib} STATIC EXCLUDE_FROM_ALL ${sources})
        endif()
        set(scope PUBLIC)
        target_compile_options(${lib} PRIVATE ${EXS_MODULE_UPSTREAM_OPTIONS})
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
        if(configured)
            _exs_module_library(dep_lib ${app} ${dep} "${config_dir}")
        else()
            set(dep_lib exs_module_${dep})
        endif()
        target_link_libraries(${lib} ${scope} ${dep_lib})
    endforeach()

    # A Module can finish its library itself (e.g. Os adds the Target's Port).
    if(COMMAND exs_module_${name}_setup)
        cmake_language(CALL exs_module_${name}_setup ${lib} ${app})
    endif()
endfunction()

# exs_module_libraries(<out-var> <app> <config-dir> <Name...>)
# Libraries for the Modules an Application uses (and their dependencies).
function(exs_module_libraries out app config_dir)
    exs_module_closure(modules ${ARGN})
    set_property(GLOBAL PROPERTY EXS_APPLICATION_${app}_MODULES ${modules})
    set(libs "")
    foreach(name IN LISTS modules)
        _exs_module_library(lib ${app} ${name} "${config_dir}")
        list(APPEND libs ${lib})
    endforeach()
    set(${out} ${libs} PARENT_SCOPE)
endfunction()

# exs_module_generator_args(<out-var> <Name...>): --module arguments for the Config
# Generator: every configured Module among the Modules and their dependencies.
function(exs_module_generator_args out)
    exs_module_closure(modules ${ARGN})
    set(args "")
    foreach(name IN LISTS modules)
        get_property(configured GLOBAL PROPERTY EXS_MODULE_${name}_CONFIGURED)
        if(configured)
            get_property(dir GLOBAL PROPERTY EXS_MODULE_${name}_DIR)
            list(APPEND args --module "${dir}")
        endif()
    endforeach()
    set(${out} ${args} PARENT_SCOPE)
endfunction()

# exs_add_generator_tests(): one test per Domain and per Module Generator with tests/*.star.
function(exs_add_generator_tests)
    file(GLOB domain_dirs LIST_DIRECTORIES true "${EXS_DOMAINS_DIR}/*")
    get_property(modules GLOBAL PROPERTY EXS_MODULES)
    set(owners "")
    foreach(d IN LISTS domain_dirs)
        list(APPEND owners "domain-${d}")
    endforeach()
    foreach(name IN LISTS modules)
        get_property(dir GLOBAL PROPERTY EXS_MODULE_${name}_DIR)
        list(APPEND owners "module-${dir}/generator")
    endforeach()
    foreach(owner IN LISTS owners)
        string(REGEX REPLACE "^(domain|module)-" "" dir "${owner}")
        string(REGEX MATCH "^(domain|module)" kind "${owner}")
        file(GLOB tests CONFIGURE_DEPENDS "${dir}/tests/*.star")
        if(NOT tests)
            continue()
        endif()
        if(kind STREQUAL "module")
            cmake_path(GET dir PARENT_PATH module_dir)
            cmake_path(GET module_dir FILENAME name)
            # The test sees the Modules it uses, as in an Application that has them.
            get_property(uses GLOBAL PROPERTY EXS_MODULE_${name}_USES)
            exs_module_generator_args(module_args ${name} ${uses})
        else()
            cmake_path(GET dir FILENAME name)
            set(module_args "")
        endif()
        add_test(NAME ${kind}-${name}-tests
            COMMAND ${EXS_CONFIG_GENERATOR} test --domains "${EXS_DOMAINS_DIR}" ${module_args} ${tests})
        set_tests_properties(${kind}-${name}-tests PROPERTIES TIMEOUT 900 LABELS "generator")
    endforeach()
endfunction()

# Declare every Module.
file(GLOB _exs_module_dirs LIST_DIRECTORIES true "${EXS_MODULES_DIR}/*")
foreach(_dir IN LISTS _exs_module_dirs)
    cmake_path(GET _dir FILENAME _name)
    if(EXISTS "${_dir}/${_name}.cmake")
        include("${_dir}/${_name}.cmake")
    endif()
endforeach()
