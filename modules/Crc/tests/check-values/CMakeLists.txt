# SPDX-License-Identifier: Apache-2.0
eac_add_application(crc-check-values
    SOURCES test.c
    MODULES Crc
    CONFIG_SOURCE config.star
    LIBRARIES eac::module_test
    MODULE_TEST
)
