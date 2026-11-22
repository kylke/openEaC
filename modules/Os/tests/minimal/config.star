# SPDX-License-Identifier: Apache-2.0
# Config Source of the os-minimal Module Test: the smallest OS Config, one task and
# nothing else (no alarm, no event, no hook). generated/config/ is generated from this file.

os()
task(name = "TaskMain", priority = 1, autostart = True)
