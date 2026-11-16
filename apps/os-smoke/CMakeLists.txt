# SPDX-License-Identifier: Apache-2.0
exs_add_application(os-smoke
    SOURCES src/OsSmoke.c
    CONFIG_DIR config
    LIBRARIES exs::scenario
    SCENARIO
)
