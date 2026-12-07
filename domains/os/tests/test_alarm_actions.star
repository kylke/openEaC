# SPDX-License-Identifier: Apache-2.0
# OS Domain: an alarm has exactly one action, activate = "<task>" or set_event
# with task (alarm-one-action), whatever else is given with it.

def test_activate_with_a_task_is_refused():
    task(name = "A", priority = 1, events = ["Ev"])
    alarm(name = "Al", activate = "A", task = "A")
    assert_fails(validate, "alarm `Al`: give either activate, or set_event with task")

def test_a_task_without_an_event_is_refused():
    task(name = "A", priority = 1, events = ["Ev"])
    alarm(name = "Al", task = "A")
    assert_fails(validate, "alarm `Al`: give either activate, or set_event with task")

def test_each_action_alone_passes():
    task(name = "A", priority = 1, events = ["Ev"])
    alarm(name = "Wake", activate = "A")
    alarm(name = "Signal", set_event = "Ev", task = "A")
    validate()
