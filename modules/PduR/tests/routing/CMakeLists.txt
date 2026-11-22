# SPDX-License-Identifier: Apache-2.0
# PduR routes PDUs between Com and CanIf; the test stands in for both.
eac_add_application(pdur-routing
    SOURCES test.c
    MODULES PduR Com CanIf
    STANDS_IN_FOR Com CanIf
    CONFIG_SOURCE config.star
    LIBRARIES eac::module_test
    MODULE_TEST
)
