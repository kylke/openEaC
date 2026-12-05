# SPDX-License-Identifier: Apache-2.0
# Development Domain: the defaults of development() and the accessor every reader
# uses, so a default is written once (adr/0005). Loaded by domain.star and by the
# Module Generators and Rules that read development(); it defines no Config
# Source built-in.

DEFAULTS = struct(error_detection = True, version_info_apis = False, halt = None)

def development_policy(objects):
    """The Application's development() settings, or the defaults when its Config
    Source does not call development(). objects: reads `development`."""
    settings = objects.development
    return settings[0] if settings else DEFAULTS
