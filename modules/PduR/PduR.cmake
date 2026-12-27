# SPDX-License-Identifier: Apache-2.0
#
# PduR Module: routes PDUs between Com and the bus interfaces (CanIf). Its Config
# names the routes and the Modules at both ends, so the library is built per
# Application. PduR_MemMap.h and SchM_PduR.h come from eac::integration.
eac_module(PduR
    SOURCES impl/BSWCode/PduR/src/*.c
    INCLUDES impl/BSWCode/PduR/inc
    LINK eac::integration
)
