# SPDX-License-Identifier: Apache-2.0
eac_add_application(det-smoke
    SOURCES src/DetSmoke.c
    MODULES Det
    CONFIG_SOURCE config.star
    LIBRARIES eac::scenario
    SCENARIO
)
