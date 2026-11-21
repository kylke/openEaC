# SPDX-License-Identifier: Apache-2.0
eac_add_application(os-minimal
    SOURCES src/OsMinimal.c
    MODULES Os
    CONFIG_SOURCE config.star
    LIBRARIES eac::scenario
    SCENARIO
)
