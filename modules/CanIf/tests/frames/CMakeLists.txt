# SPDX-License-Identifier: Apache-2.0
# CanIf turns PDUs into CAN frames and back; the test stands in for PduR above it
# and plays the CAN driver below it (driver/Can.h, Can_* in test.c).
add_library(canif-frames-can INTERFACE)
target_include_directories(canif-frames-can INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/driver")
target_link_libraries(canif-frames-can INTERFACE eac_module_Common eac::integration)

eac_add_application(canif-frames
    SOURCES test.c
    MODULES CanIf PduR Com
    STANDS_IN_FOR PduR Com
    CAN_DRIVER canif-frames-can
    CONFIG_SOURCE config.star
    LIBRARIES eac::module_test
    MODULE_TEST
)
