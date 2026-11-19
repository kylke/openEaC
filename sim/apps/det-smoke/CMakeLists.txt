# SPDX-License-Identifier: Apache-2.0
exs_add_application(det-smoke
    SOURCES src/DetSmoke.c
    MODULES Det
    CONFIG_SOURCE config.star
    LIBRARIES exs::scenario
    SCENARIO
)
