# SPDX-License-Identifier: Apache-2.0
# Development Domain.

def test_defaults_pass():
    development()
    error_hook(function = "App_OnError")
    validate()

def test_development_is_declared_once():
    development()
    development()
    assert_fails(validate, "development() called more than once")

def test_halt_must_be_a_c_function_name():
    development(halt = "App Halt")
    assert_fails(validate, "halt `App Halt` is not a C function name")

def test_hook_must_be_a_c_function_name():
    error_hook(function = "1stHook")
    assert_fails(validate, "error_hook `1stHook` is not a C function name")

def test_hook_is_declared_once():
    error_hook(function = "App_OnError")
    error_hook(function = "App_OnError", reports = ["runtime"])
    assert_fails(validate, "error_hook `App_OnError` already declared (at ")
    assert_fails(validate, "test_development.star:23:")

def test_unknown_report_kind():
    error_hook(function = "App_OnError", reports = ["fatal"])
    assert_fails(validate, "unknown report kind `fatal`")

def test_reports_must_not_be_empty():
    error_hook(function = "App_OnError", reports = [])
    assert_fails(validate, "reports must name at least one of development, runtime, transient")

def test_report_kind_listed_twice():
    error_hook(function = "App_OnError", reports = ["runtime", "runtime"])
    assert_fails(validate, "lists `runtime` twice")

def test_halt_is_not_also_an_error_hook():
    development(halt = "App_OnError")
    error_hook(function = "App_OnError")  # line 42
    assert_fails(validate, "error_hook `App_OnError` is also development(halt) (at ")
    assert_fails(validate, "test_development.star:42:")

def test_a_halt_and_hooks_of_other_names_pass():
    development(halt = "App_Halt")
    error_hook(function = "App_OnError")
    error_hook(function = "App_OnRuntimeError", reports = ["runtime"])
    validate()
