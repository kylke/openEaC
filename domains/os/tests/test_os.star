# SPDX-License-Identifier: Apache-2.0
# OS Domain: its Rules. Each test_* starts with no objects.

def test_valid_declarations_pass():
    os(startup_hook = True, tick_us = 1000)
    task(name = "A", priority = 1, autostart = True, events = ["Ev"])
    task(name = "B", priority = 2)
    alarm(name = "Al", activate = "B")
    alarm(name = "Wake", set_event = "Ev", task = "A")
    validate()

def test_names_are_unique_across_tasks_alarms_and_events():
    task(name = "A", priority = 1)
    task(name = "A", priority = 2)
    assert_fails(validate, "name `A` already used (declared at ")

def test_event_names_share_the_namespace():
    task(name = "A", priority = 1, events = ["B"])
    task(name = "B", priority = 2)
    assert_fails(validate, "name `B` already used")

def test_an_event_is_listed_once_per_task():
    task(name = "A", priority = 1, events = ["Ev", "Ev"])
    assert_fails(validate, "task `A` lists event `Ev` twice")

def test_events_are_shared_between_tasks():
    task(name = "A", priority = 1, events = ["Ev"])
    task(name = "B", priority = 2, events = ["Ev"])
    validate()

def test_alarm_needs_exactly_one_action():
    task(name = "A", priority = 1, events = ["Ev"])
    alarm(name = "None")
    alarm(name = "Both", activate = "A", set_event = "Ev", task = "A")
    alarm(name = "NoTask", set_event = "Ev")
    assert_fails(validate, "alarm `None`: give either activate, or set_event with task")
    assert_fails(validate, "alarm `Both`: give either activate, or set_event with task")
    assert_fails(validate, "alarm `NoTask`: set_event needs task")

def test_every_error_is_reported():
    task(name = "A", priority = -1)
    task(name = "B", priority = -2)
    assert_fails(validate, "task `A`: priority must not be negative")
    assert_fails(validate, "task `B`: priority must not be negative")

def test_alarm_targets_a_declared_task():
    alarm(name = "Al", activate = "Nope")
    assert_fails(validate, "alarm `Al`: unknown task `Nope`")

def test_set_event_needs_the_event_on_the_task():
    task(name = "A", priority = 1)
    alarm(name = "Al", set_event = "Ev", task = "A")
    assert_fails(validate, "alarm `Al`: task `A` has no event `Ev`")

def test_errors_point_at_the_declaring_line():
    task(name = "A", priority = 1)
    task(name = "A", priority = 2)  # line 57
    assert_fails(validate, "test_os.star:57:")

def test_types_are_checked_at_the_call():
    assert_fails(lambda: task(name = "A", priority = "high"), "priority")

def test_negative_values_are_rejected():
    task(name = "A", priority = -1)
    assert_fails(validate, "task `A`: priority must not be negative")

def test_os_settings_are_declared_once():
    os()
    os()
    assert_fails(validate, "os() called more than once")

def test_names_are_c_identifiers():
    task(name = "A", priority = 1, events = ["Ev-1"])
    assert_fails(validate, "name `Ev-1` is not a C identifier")

def test_names_are_not_c_keywords():
    task(name = "A", priority = 1, events = ["default"])
    assert_fails(validate, "name `default` is a C keyword")

def test_tick_must_be_positive():
    os(tick_us = 0)
    assert_fails(validate, "tick_us must be positive, got 0")

def test_stack_size_must_not_be_negative():
    task(name = "A", priority = 1, stack_size = -8)
    assert_fails(validate, "task `A`: stack_size must not be negative")

def test_the_lowest_accepted_values_pass():
    # The OS Domain refuses only negative values; the Os Module's Rules hold its kernel's limits.
    task(name = "A", priority = 0, stack_size = 0)
    os(tick_us = 1)
    validate()
