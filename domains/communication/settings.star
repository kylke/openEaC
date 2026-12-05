# SPDX-License-Identifier: Apache-2.0
# Communication Domain: the defaults of communication() and the accessor every
# reader uses, so a default is written once (adr/0005). Loaded by the Domain's
# domain.star and rules.star, and by the Module Generators and Rules that read
# communication(); it defines no Config Source built-in.

DEFAULTS = struct(main_period_ms = 10)

def communication_settings(objects):
    """The Application's communication() settings, or the defaults when its Config
    Source does not call communication(). objects: reads `communication`."""
    settings = objects.communication
    return settings[0] if settings else DEFAULTS
