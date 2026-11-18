# SPDX-License-Identifier: Apache-2.0
# Config Source of the os-smoke Scenario (see adr/0003).
# Work in progress: only tasks are generated so far; config/ is still the Stub Config.

task(name = "TaskWaiter", priority = 1, autostart = True, events = ["EvWake"])
task(name = "TaskHigh", priority = 3)
task(name = "TaskPeriodic", priority = 2)
