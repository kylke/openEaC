# SPDX-License-Identifier: Apache-2.0
# Det Module Generator: hook tables, switches derived from policies and neighbours.

def _context():
    return generate("Det")["Det_Cfg.h"][1]

def test_without_declarations_det_has_no_hooks_and_no_halt_function():
    ctx = _context()
    assert_eq(ctx["error_hooks"], [])
    assert_eq(ctx["runtime_error_callouts"], [])
    assert_eq(ctx["transient_fault_callouts"], [])
    assert_eq(ctx["halt"], None)
    assert_eq(ctx["version_info_api"], False)

def test_hooks_are_split_by_report_kind_in_declaration_order():
    error_hook(function = "Zed", reports = ["runtime", "development"])
    error_hook(function = "Alpha")
    error_hook(function = "Mid", reports = ["transient"])
    ctx = _context()
    assert_eq(ctx["error_hooks"], ["Zed", "Alpha"])
    assert_eq(ctx["runtime_error_callouts"], ["Zed", "Alpha"])
    assert_eq(ctx["transient_fault_callouts"], ["Alpha", "Mid"])
    assert_eq(ctx["hook_functions"], ["Zed", "Alpha", "Mid"])

def test_version_info_api_follows_the_project_policy():
    development(version_info_apis = True, halt = "App_Halt")
    ctx = _context()
    assert_eq(ctx["version_info_api"], True)
    assert_eq(ctx["halt"], "App_Halt")

def test_dlt_forwarding_needs_a_dlt_module():
    assert_eq(_context()["forward_to_dlt"], False)

def test_det_names_are_reserved():
    error_hook(function = "Det_ReportError")
    assert_fails(lambda: generate("Det"), "error_hook `Det_ReportError`: the Det_ prefix belongs to the Det Module")

def test_four_files():
    assert_eq(sorted(generate("Det").keys()), ["Det_Cfg.c", "Det_Cfg.h", "Det_Externals.c", "Det_Externals.h"])

def test_a_reserved_name_points_at_its_declaration():
    error_hook(function = "App_OnError")
    development(halt = "Det_Halt")  # line 43
    assert_fails(lambda: generate("Det"), "halt `Det_Halt`: the Det_ prefix belongs to the Det Module")
    assert_fails(lambda: generate("Det"), "test_generate.star:43:")
