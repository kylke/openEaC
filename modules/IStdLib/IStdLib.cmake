# SPDX-License-Identifier: Apache-2.0
# IStdLib library Module: memory copy, set and compare for the BSW Modules.
# IStdLib_MemMap.h includes MemMap.h, from exs::integration.
exs_module(IStdLib
    SOURCES impl/BSWCode/Libraries/IStdLib/src/*.c
    INCLUDES impl/BSWCode/Libraries/IStdLib/inc impl/BSWCode/Libraries/IStdLib/src
    LINK exs::integration
)
