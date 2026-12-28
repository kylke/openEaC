# SPDX-License-Identifier: Apache-2.0
eac_add_application(e2e-profiles
    SOURCES test.c
    MODULES E2E
    CONFIG_SOURCE config.star
    LIBRARIES eac::module_test
    MODULE_TEST
)
