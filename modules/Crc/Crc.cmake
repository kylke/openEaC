# SPDX-License-Identifier: Apache-2.0
# Crc library Module. Not yet built by any Application; needs a Module Generator for Crc_Cfg.h first.
eac_module(Crc
    SOURCES impl/BSWCode/Libraries/Crc/src/*.c
    INCLUDES impl/BSWCode/Libraries/Crc/inc impl/BSWCode/Libraries/Crc/src
)
