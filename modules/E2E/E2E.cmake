# SPDX-License-Identifier: Apache-2.0
# E2E library Module: end-to-end protection. It has no Config, but Crc, which it
# depends on, has one: both are built per Application.
# E2E_MemMap.h includes MemMap.h, from eac::integration.
eac_module(E2E
    SOURCES impl/BSWCode/Libraries/E2E/src/*.c
    INCLUDES impl/BSWCode/Libraries/E2E/inc impl/BSWCode/Libraries/E2E/src
    LINK eac::integration
)
