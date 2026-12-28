# SPDX-License-Identifier: Apache-2.0
# Config Source of the os-full Module Test (see adr/0003).
# generated/config/ is generated from this file: edit here, then build the config-os-full target.
#
# The Os Module Generator adds what every core needs: the idle task, the system
# counter SystemTimer_Core0 (1 tick = tick_us) and the ISR driving it.

os(startup_hook = True, shutdown_hook = True, error_hook = True, pretask_hook = True, posttask_hook = True, tick_us = 1000)

# Tick: also a parameter of the kernel's GetAlarm(), which must still compile.
task(name = "TaskWaiter", priority = 1, autostart = True, events = ["EvWake", "Tick"])
task(name = "TaskHigh", priority = 3)
task(name = "TaskPeriodic", priority = 2)

alarm(name = "AlarmPeriodic", counter = "SystemTimer_Core0", activate = "TaskPeriodic")
