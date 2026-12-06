# SPDX-License-Identifier: Apache-2.0
# Det Module Generator (adr/0005): the EasyXMen Default Error Tracer share of an
# Application's Config. See ../README.md for how each AUTOSAR parameter maps to
# the Config Source.
#
# Reads the Development Domain: the policies and the error hooks, split into
# Det's three tables by report kind, in declaration order.

load("//domains/development/settings.star", "development_policy")

FILES = ["Det_Cfg.h", "Det_Cfg.c", "Det_Externals.h", "Det_Externals.c"]

def _generate(objects):
    policy = development_policy(objects)
    hooks = objects.error_hook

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

generator(reads = ["development", "error_hook"], generate = _generate)
