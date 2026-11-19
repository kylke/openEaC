# SPDX-License-Identifier: Apache-2.0
#
# Det Module: Default Error Tracer. Its Config (Det_Cfg.*, Det_Externals.*) names
# the Application's hook functions, so the library is built per Application.
# Det_MemMap.h and SchM_Det.h come from the project's exs::integration.
exs_module(Det
    SOURCES impl/BSWCode/Det/src/*.c
    INCLUDES impl/BSWCode/Det/inc
    LINK exs::integration
)
