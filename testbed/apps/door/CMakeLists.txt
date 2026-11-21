# SPDX-License-Identifier: Apache-2.0
# The Door ECU of the body network: an ECU Application (adr/0008), no test code.
eac_add_application(door
    SOURCES src/Door.c
    MODULES Com PduR CanIf
    CONFIG_SOURCE config.star
)
