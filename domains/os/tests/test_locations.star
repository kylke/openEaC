# SPDX-License-Identifier: Apache-2.0
# OS Domain: where its errors point, the line of the declaration at fault.

def test_a_second_os_points_at_it():
    os()
    os()  # line 6
    assert_fails(validate, "os() called more than once")
    assert_fails(validate, "test_locations.star:6:")

def test_a_tick_points_at_its_os():
    os(tick_us = 0)  # line 11
    assert_fails(validate, "tick_us must be positive, got 0")
    assert_fails(validate, "test_locations.star:11:")

def test_a_negative_priority_points_at_its_task():
    task(name = "A", priority = -1)  # line 16
    assert_fails(validate, "task `A`: priority must not be negative")
    assert_fails(validate, "test_locations.star:16:")

def test_a_negative_stack_points_at_its_task():
    task(name = "A", priority = 1, stack_size = -8)  # line 21
    assert_fails(validate, "task `A`: stack_size must not be negative")
    assert_fails(validate, "test_locations.star:21:")

def test_a_name_that_is_no_c_identifier_points_at_its_task():
    task(name = "A", priority = 1, events = ["Ev-1"])  # line 26
    assert_fails(validate, "name `Ev-1` is not a C identifier")
    assert_fails(validate, "test_locations.star:26:")

def test_an_event_listed_twice_points_at_its_task():
    task(name = "A", priority = 1, events = ["Ev", "Ev"])  # line 31
    assert_fails(validate, "task `A` lists event `Ev` twice")
    assert_fails(validate, "test_locations.star:31:")

def test_an_alarm_without_its_task_points_at_it():
    alarm(name = "Al", set_event = "Ev")  # line 36
    assert_fails(validate, "alarm `Al`: set_event needs task")
    assert_fails(validate, "test_locations.star:36:")

def test_an_alarm_without_an_action_points_at_it():
    alarm(name = "Al")  # line 41
    assert_fails(validate, "alarm `Al`: give either activate, or set_event with task")
    assert_fails(validate, "test_locations.star:41:")

def test_an_alarm_of_an_unknown_task_points_at_it():
    alarm(name = "Al", activate = "Nope")  # line 46
    assert_fails(validate, "alarm `Al`: unknown task `Nope`")
    assert_fails(validate, "test_locations.star:46:")

def test_an_alarm_setting_an_event_its_task_lacks_points_at_it():
    task(name = "A", priority = 1, events = ["Ev"])
    alarm(name = "Al", set_event = "Other", task = "A")  # line 52
    assert_fails(validate, "alarm `Al`: task `A` has no event `Other`")
    assert_fails(validate, "test_locations.star:52:")
