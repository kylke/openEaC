# SPDX-License-Identifier: Apache-2.0
exs_add_application(os-smoke
    SOURCES src/OsSmoke.c
    MODULES Os
    CONFIG_SOURCE config.star
    LIBRARIES exs::scenario
    SCENARIO
)
