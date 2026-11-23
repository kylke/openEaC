# SPDX-License-Identifier: Apache-2.0
#
# Crc library Module. Its Config (Crc_Cfg.h) chooses the CRC routines and their
# methods, so the library is built per Application. Crc_MemMap.h comes from the
# project's eac::integration.
eac_module(Crc
    SOURCES impl/BSWCode/Libraries/Crc/src/*.c
    INCLUDES impl/BSWCode/Libraries/Crc/inc impl/BSWCode/Libraries/Crc/src
    LINK eac::integration
)
