# SPDX-License-Identifier: Apache-2.0
# The Door's code again, with the Config of a release (config.star). Run by the
# same Black-box Tests as the Door (blackbox-door-release).
eac_add_application(door-release
    SOURCES ../door/src/Door.c
    MODULES Com PduR CanIf
    CONFIG_SOURCE config.star
)
