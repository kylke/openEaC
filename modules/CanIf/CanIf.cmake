# SPDX-License-Identifier: Apache-2.0
#
# CanIf Module: the CAN Interface between PduR and the CAN driver. Its Config
# names CAN ids, controllers and the driver's functions, so the library is built
# per Application. CanIf_MemMap.h and SchM_CanIf.h come from exs::integration.
#
# The CAN driver depends on the Target. exs::target_can provides Can.h and
# Can_GeneralTypes.h, and in property EXS_CAN_SOURCES the driver sources: they
# include CanIf's callback headers, so they are compiled with CanIf, per Application.
exs_module(CanIf
    SOURCES impl/BSWCode/CanIf/src/*.c
    INCLUDES impl/BSWCode/CanIf/inc
    LINK exs::target_can exs::integration
)

function(exs_module_CanIf_setup lib)
    get_target_property(sources exs::target_can EXS_CAN_SOURCES)
    if(NOT sources)
        message(FATAL_ERROR "CanIf: exs::target_can does not set EXS_CAN_SOURCES")
    endif()
    target_sources(${lib} PRIVATE ${sources})
    # The driver is project code: strict warnings, even inside this library.
    set_source_files_properties(${sources} TARGET_DIRECTORY ${lib} PROPERTIES COMPILE_OPTIONS "${EXS_STRICT_WARNINGS}")
endfunction()
