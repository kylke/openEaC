# SPDX-License-Identifier: Apache-2.0
# Com packs and unpacks Signals of every kind of layout; the test stands in for PduR below it, and
# for CanIf, which nothing calls once PduR is stood in for.
eac_add_application(com-widths
    SOURCES test.c
    MODULES Com PduR CanIf
    STANDS_IN_FOR PduR CanIf
    CONFIG_SOURCE config.star
    LIBRARIES eac::module_test
    MODULE_TEST
)
