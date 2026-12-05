# SPDX-License-Identifier: Apache-2.0
# OS Domain: the defaults of os() and the accessor every reader uses, so a default
# is written once (adr/0005). Loaded by domain.star and by the Module Generators
# and Rules that read os() (the Os Module's); it defines no Config Source built-in.

DEFAULTS = struct(
    startup_hook = False,
    shutdown_hook = False,
    error_hook = False,
    pretask_hook = False,
    posttask_hook = False,
    tick_us = 1000,
)

def os_settings(objects):
    """The Application's os() settings, or the defaults when its Config Source does
    not call os(). objects: reads `os`."""
    settings = objects.os
    return settings[0] if settings else DEFAULTS
