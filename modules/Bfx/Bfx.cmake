# SPDX-License-Identifier: Apache-2.0
# Bfx library Module: bit fields. Compiled in every build, not used by an Application yet.
# Bfx_MemMap.h includes MemMap.h, from eac::integration.
eac_module(Bfx
    SOURCES impl/BSWCode/Libraries/Bfx/src/*.c
    INCLUDES impl/BSWCode/Libraries/Bfx/inc impl/BSWCode/Libraries/Bfx/src
    LINK eac::integration
)
