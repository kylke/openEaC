# SPDX-License-Identifier: Apache-2.0
# Development Domain: where its errors point, the line of the declaration at fault.

def test_a_second_development_points_at_it():
    development()
    development(error_detection = False)  # line 6
    assert_fails(validate, "development() called more than once")
    assert_fails(validate, "test_locations.star:6:")

def test_a_halt_that_is_no_c_function_points_at_its_development():
    development(halt = "App Halt")  # line 11
    assert_fails(validate, "halt `App Halt` is not a C function name")
    assert_fails(validate, "test_locations.star:11:")

def test_a_hook_that_is_no_c_function_points_at_it():
    error_hook(function = "App OnError")  # line 16
    assert_fails(validate, "error_hook `App OnError` is not a C function name")
    assert_fails(validate, "test_locations.star:16:")

def test_a_second_hook_of_the_same_function_points_at_it():
    error_hook(function = "App_OnError")
    error_hook(function = "App_OnError", reports = ["runtime"])  # line 22
    assert_fails(validate, "error_hook `App_OnError` already declared (at ")
    assert_fails(validate, "test_locations.star:22:")

def test_a_hook_without_reports_points_at_it():
    error_hook(function = "App_OnError", reports = [])  # line 27
    assert_fails(validate, "error_hook `App_OnError`: reports must name at least one of ")
    assert_fails(validate, "test_locations.star:27:")

def test_an_unknown_report_kind_points_at_its_hook():
    error_hook(function = "App_OnError", reports = ["fatal"])  # line 32
    assert_fails(validate, "error_hook `App_OnError`: unknown report kind `fatal`")
    assert_fails(validate, "test_locations.star:32:")

def test_a_report_kind_listed_twice_points_at_its_hook():
    error_hook(function = "App_OnError", reports = ["runtime", "runtime"])  # line 37
    assert_fails(validate, "error_hook `App_OnError` lists `runtime` twice")
    assert_fails(validate, "test_locations.star:37:")
