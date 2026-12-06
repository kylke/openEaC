# SPDX-License-Identifier: Apache-2.0
# Det Module: its Rules (adr/0012).

load("//domains/development/settings.star", "development_policy")

def _no_det_names(objects):
    # A function named like Det's own API would call Det from within Det.
    policy = development_policy(objects)
    named = [(policy, "halt", policy.halt)] + [(h, "error_hook", h.function) for h in objects.error_hook]
    for obj, what, name in named:
        if name != None and name.startswith("Det_"):
            error(obj, "%s `%s`: the Det_ prefix belongs to the Det Module" % (what, name))

rule(name = "no-det-names", reads = ["development", "error_hook"], check = _no_det_names)
