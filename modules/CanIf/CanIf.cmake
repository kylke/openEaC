# SPDX-License-Identifier: Apache-2.0
#
# CanIf Module: the CAN Interface between PduR and the CAN driver. Its Config
# names CAN ids, controllers and the driver's functions, so the library is built
# per Application. CanIf_MemMap.h and SchM_CanIf.h come from eac::integration.
#
# The CAN driver depends on the Target. eac::target_can provides Can.h, and in
# property EAC_CAN_SOURCES the driver sources: they include CanIf's callback
# headers, so they are compiled with CanIf, per Application. A Module Test has no
# bus: it stands in for CanIf, or brings its own driver (eac_add_application(CAN_DRIVER)).
eac_module(CanIf
    SOURCES impl/BSWCode/CanIf/src/*.c
    INCLUDES impl/BSWCode/CanIf/inc
    LINK eac::integration
)

function(eac_module_CanIf_setup lib app)
    get_property(driver GLOBAL PROPERTY EAC_APPLICATION_${app}_CAN_DRIVER)
    get_property(module_test GLOBAL PROPERTY EAC_APPLICATION_${app}_MODULE_TEST)
    eac_module_stands_in(stood_in ${app} CanIf)
    if(stood_in)
        set(scope INTERFACE)
    else()
        set(scope PUBLIC)
    endif()
    if(driver)
        # The Application's own Can.h; it defines the driver's functions.
        target_link_libraries(${lib} ${scope} ${driver})
        return()
    endif()
    if(stood_in)
        # Headers only (Can.h): nothing calls the driver.
        target_link_libraries(${lib} INTERFACE eac::target_can)
        return()
    endif()
    if(module_test)
        message(FATAL_ERROR "${app}: a Module Test has no bus; stand in for CanIf (STANDS_IN_FOR CanIf) or bring a CAN_DRIVER")
    endif()
    get_target_property(sources eac::target_can EAC_CAN_SOURCES)
    if(NOT sources)
        message(FATAL_ERROR "CanIf: eac::target_can does not set EAC_CAN_SOURCES")
    endif()
    target_link_libraries(${lib} PUBLIC eac::target_can)
    target_sources(${lib} PRIVATE ${sources})
    # The driver is project code: strict warnings, even inside this library.
    set_source_files_properties(${sources} TARGET_DIRECTORY ${lib} PROPERTIES COMPILE_OPTIONS "${EAC_STRICT_WARNINGS}")
endfunction()
