# SPDX-License-Identifier: Apache-2.0
# Priorities from the lowest to the highest the OS supports, in different words
# of the ready queue's bit map (32 priorities each); an alarm that sets an event.
os(error_hook = True, tick_us = 1000)
task(name = "TaskLow", priority = 1, autostart = True)
task(name = "TaskMid", priority = 40)
task(name = "TaskEvent", priority = 100, autostart = True, events = ["EvAlarm"])
task(name = "TaskTop", priority = 254)
alarm(name = "AlarmEvent", set_event = "EvAlarm", task = "TaskEvent")
