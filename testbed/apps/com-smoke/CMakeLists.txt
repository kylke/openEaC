# SPDX-License-Identifier: Apache-2.0
eac_add_application(com-smoke
    SOURCES src/ComSmoke.c
    MODULES Com PduR CanIf
    CONFIG_SOURCE config.star
    LIBRARIES eac::scenario
    SCENARIO
)
