# SPDX-License-Identifier: Apache-2.0
# Det Module Generator (adr/0005): the EasyXMen Default Error Tracer share of an
# Application's Config. See ../README.md for how each AUTOSAR parameter maps to
# the Config Source.
#
# Reads the Development Domain: the policies and the error hooks, split into
# Det's three tables by report kind, in declaration order.

FILES = ["Det_Cfg.h", "Det_Cfg.c", "Det_Externals.h", "Det_Externals.c"]

def _no_det_names(obj, what, name):
    # A hook named like Det's own API would call Det from within Det.
    if name.startswith("Det_"):
        error(obj, "%s `%s`: the Det_ prefix belongs to the Det Module" % (what, name))

def generate(objects):
    settings = objects.get("development", [])
    policy = settings[0] if settings else struct(version_info_apis = False, halt = None)
    hooks = objects.get("error_hook", [])

    if policy.halt != None:
        _no_det_names(settings[0], "halt", policy.halt)
    for h in hooks:
        _no_det_names(h, "error_hook", h.function)

    def table(kind):
        return [h.function for h in hooks if kind in h.reports]

    context = struct(
        version_info_api = policy.version_info_apis,
        forward_to_dlt = "Dlt" in modules(),
        error_hooks = table("development"),
        runtime_error_callouts = table("runtime"),
        transient_fault_callouts = table("transient"),
        hook_functions = [h.function for h in hooks],
        halt = policy.halt,
    )
    return {f: (f + ".j2", context) for f in FILES}
