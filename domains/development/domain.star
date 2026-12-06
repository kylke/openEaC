# SPDX-License-Identifier: Apache-2.0
# Development Domain: project-wide development policies and the functions told
# about reported errors (adr/0005). Read by the Module Generators of Det (the
# hooks) and of the BSW Modules (error detection, version info APIs: Com, PduR,
# CanIf), and by Det's Rules. Its own Rules are in rules.star (adr/0012).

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
    stops execution (void f(void)), e.g. to log or end a test run; never also
    an error_hook."""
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
