# SPDX-License-Identifier: Apache-2.0
# Development Domain.

def test_defaults_pass():
    development()
    error_hook(function = "App_OnError")
    check()

def test_development_is_declared_once():
    development()
    development()
    assert_fails(check, "development() called more than once")

def test_halt_must_be_a_c_function_name():
    development(halt = "App Halt")
    assert_fails(check, "halt `App Halt` is not a C function name")

def test_hook_must_be_a_c_function_name():
    error_hook(function = "1stHook")
    assert_fails(check, "error_hook `1stHook` is not a C function name")

def test_hook_is_declared_once():
    error_hook(function = "App_OnError")
    error_hook(function = "App_OnError", reports = ["runtime"])
    assert_fails(check, "error_hook `App_OnError` already declared (at ")
    assert_fails(check, "test_development.star:23:")

def test_unknown_report_kind():
    error_hook(function = "App_OnError", reports = ["fatal"])
    assert_fails(check, "unknown report kind `fatal`")

def test_reports_must_not_be_empty():
    error_hook(function = "App_OnError", reports = [])
    assert_fails(check, "reports must name at least one of development, runtime, transient")

def test_report_kind_listed_twice():
    error_hook(function = "App_OnError", reports = ["runtime", "runtime"])
    assert_fails(check, "lists `runtime` twice")

def test_halt_is_not_also_an_error_hook():
    # Det_Externals.h would declare the function twice, with two signatures.
    development(halt = "App_OnError")
    error_hook(function = "App_OnError")  # line 43
    assert_fails(check, "error_hook `App_OnError` is also development(halt) (at ")
    assert_fails(check, "test_development.star:43:")
