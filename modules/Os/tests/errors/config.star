# SPDX-License-Identifier: Apache-2.0
os(error_hook = True, tick_us = 1000)
task(name = "TaskMain", priority = 2, autostart = True, events = ["EvMain"])
task(name = "TaskBasic", priority = 3)
task(name = "TaskSuspended", priority = 1, events = ["EvOther"])
alarm(name = "AlarmMain", set_event = "EvMain", task = "TaskMain")
