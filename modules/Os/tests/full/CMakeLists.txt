# SPDX-License-Identifier: Apache-2.0
eac_add_application(os-full
    SOURCES test.c
    MODULES Os
    CONFIG_SOURCE config.star
    LIBRARIES eac::module_test
    MODULE_TEST
)
