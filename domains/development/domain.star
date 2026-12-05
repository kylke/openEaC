# SPDX-License-Identifier: Apache-2.0
# Development Domain: project-wide development policies and the functions told
# about reported errors (adr/0005). Read by the Det Module Generator; later by
# every BSW Module Generator (error detection, version info APIs).

load("//domains/development/settings.star", _DEFAULTS = "DEFAULTS")

REPORTS = ["development", "runtime", "transient"]

def development(
        *,
        error_detection: bool = _DEFAULTS.error_detection,
        version_info_apis: bool = _DEFAULTS.version_info_apis,
        halt: str | None = _DEFAULTS.halt):
    """Project-wide policies. error_detection: BSW modules check their inputs and
    report development errors. version_info_apis: every BSW module provides
    <Module>_GetVersionInfo. halt: C function called when a development error
    stops execution (void f(void)), e.g. to log or end a test run."""
    declare(
        "development",
        error_detection = error_detection,
        version_info_apis = version_info_apis,
        halt = halt,
    )

def error_hook(*, function: str, reports: list[str] = REPORTS):
    """A C function told about reported errors, with the signature of the report
    functions: Std_ReturnType f(uint16 moduleId, uint8 instanceId, uint8 apiId,
    uint8 errorId). reports: which kinds ("development", "runtime", "transient").
    Hooks are called in declaration order. A development error stops execution
    unless a hook returns E_NOT_OK."""
    declare("error_hook", function = function, reports = reports)

def _check(objects):
    settings = objects.get("development", [])
    hooks = objects.get("error_hook", [])

    if len(settings) > 1:
        error(settings[1], "development() called more than once")
    for s in settings:
        if s.halt != None and not is_c_identifier(s.halt):
            error(s, "halt `%s` is not a C function name" % s.halt)

    hooked_at = {}
    for h in hooks:
        if not is_c_identifier(h.function):
            error(h, "error_hook `%s` is not a C function name" % h.function)
        if h.function in hooked_at:
            error(h, "error_hook `%s` already declared (at %s)" % (h.function, hooked_at[h.function]))
        hooked_at[h.function] = h.location
        if settings and settings[0].halt == h.function:
            error(h, "error_hook `%s` is also development(halt) (at %s): a halt function is void f(void), a hook is not" % (h.function, settings[0].location))
        if not h.reports:
            error(h, "error_hook `%s`: reports must name at least one of %s" % (h.function, ", ".join(REPORTS)))
        seen = []
        for r in h.reports:
            if r not in REPORTS:
                error(h, "error_hook `%s`: unknown report kind `%s` (use %s)" % (h.function, r, ", ".join(REPORTS)))
            if r in seen:
                error(h, "error_hook `%s` lists `%s` twice" % (h.function, r))
            seen.append(r)
