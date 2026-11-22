# SPDX-License-Identifier: Apache-2.0
eac_add_application(det-reports
    SOURCES test.c
    MODULES Det
    CONFIG_SOURCE config.star
    LIBRARIES eac::module_test
    MODULE_TEST
)
