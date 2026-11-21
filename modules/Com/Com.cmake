# SPDX-License-Identifier: Apache-2.0
#
# Com Module: packs Signals into Frames and unpacks them (AUTOSAR COM). Its
# Config describes the Application's Signals and Frames, so the library is
# built per Application. Com_MemMap.h and SchM_Com.h come from eac::integration.
eac_module(Com
    SOURCES impl/BSWCode/Com/src/*.c
    INCLUDES impl/BSWCode/Com/inc
    LINK eac::integration
)
