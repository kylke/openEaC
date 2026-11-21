# SPDX-License-Identifier: Apache-2.0
#
# CanIf Module: the CAN Interface between PduR and the CAN driver. Its Config
# names CAN ids, controllers and the driver's functions, so the library is built
# per Application. CanIf_MemMap.h and SchM_CanIf.h come from eac::integration.
#
# The CAN driver depends on the Target. eac::target_can provides Can.h and
# Can_GeneralTypes.h, and in properties EAC_CAN_SOURCES_<KIND> the driver sources
# for each kind of Application (SCENARIO, ECU; adr/0008): they include CanIf's
# callback headers, so they are compiled with CanIf, per Application.
eac_module(CanIf
    SOURCES impl/BSWCode/CanIf/src/*.c
    INCLUDES impl/BSWCode/CanIf/inc
    LINK eac::target_can eac::integration
)

function(eac_module_CanIf_setup lib app)
    get_property(kind GLOBAL PROPERTY EAC_APPLICATION_${app}_KIND)
    get_target_property(sources eac::target_can EAC_CAN_SOURCES_${kind})
    if(NOT sources)
        message(FATAL_ERROR "CanIf: eac::target_can does not set EAC_CAN_SOURCES_${kind}")
    endif()
    target_sources(${lib} PRIVATE ${sources})
    # The driver is project code: strict warnings, even inside this library.
    set_source_files_properties(${sources} TARGET_DIRECTORY ${lib} PROPERTIES COMPILE_OPTIONS "${EAC_STRICT_WARNINGS}")
endfunction()
