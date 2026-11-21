# SPDX-License-Identifier: Apache-2.0
eac_add_application(os-smoke
    SOURCES src/OsSmoke.c
    MODULES Os
    CONFIG_SOURCE config.star
    LIBRARIES eac::scenario
    SCENARIO
)
