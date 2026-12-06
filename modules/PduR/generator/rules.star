# SPDX-License-Identifier: Apache-2.0
# PduR Module: its Rules (adr/0012).

load(":module.star", "LOWER", "UPPER")

def _modules_routed(objects):
    for needed in [UPPER, LOWER]:
        if needed not in modules():
            error(None, "PduR routes between Com and CanIf: the Application needs the %s Module" % needed)

rule(name = "modules-routed", reads = [], check = _modules_routed)
