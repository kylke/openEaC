# SPDX-License-Identifier: Apache-2.0
# Development Domain: Rules on the policies and the error hooks (adr/0012).

load(":domain.star", "REPORTS")

def _development_once(objects):
    if len(objects.development) > 1:
        error(objects.development[1], "development() called more than once")

rule(name = "development-once", reads = ["development"], check = _development_once)

def _halt_c_function(objects):
    for s in objects.development:
        if s.halt != None and not is_c_identifier(s.halt):
            error(s, "halt `%s` is not a C function name" % s.halt)

rule(name = "halt-c-function", reads = ["development"], check = _halt_c_function)

def _hook_c_function(objects):
    for h in objects.error_hook:
        if not is_c_identifier(h.function):
            error(h, "error_hook `%s` is not a C function name" % h.function)

rule(name = "hook-c-function", reads = ["error_hook"], check = _hook_c_function)

def _hook_once(objects):
    hooked_at = {}
    for h in objects.error_hook:
        if h.function in hooked_at:
            error(h, "error_hook `%s` already declared (at %s)" % (h.function, hooked_at[h.function]))
        else:
            hooked_at[h.function] = h.location

rule(name = "hook-once", reads = ["error_hook"], check = _hook_once)

def _hook_reports(objects):
    for h in objects.error_hook:
        if not h.reports:
            error(h, "error_hook `%s`: reports must name at least one of %s" % (h.function, ", ".join(REPORTS)))

rule(name = "hook-reports-some", reads = ["error_hook"], check = _hook_reports)

def _hook_report_kinds(objects):
    for h in objects.error_hook:
        seen = []
        for r in h.reports:
            if r not in REPORTS:
                error(h, "error_hook `%s`: unknown report kind `%s` (use %s)" % (h.function, r, ", ".join(REPORTS)))
            elif r in seen:
                error(h, "error_hook `%s` lists `%s` twice" % (h.function, r))
            seen.append(r)

rule(name = "hook-report-kinds", reads = ["error_hook"], check = _hook_report_kinds)

def _halt_not_a_hook(objects):
    # Det_Externals.h would declare the function twice, with two signatures.
    for s in objects.development[:1]:
        for h in objects.error_hook:
            if s.halt != None and s.halt == h.function:
                error(h, "error_hook `%s` is also development(halt) (at %s): a halt function is void f(void), a hook is not" % (h.function, s.location))

rule(name = "halt-not-a-hook", reads = ["development", "error_hook"], check = _halt_not_a_hook)
