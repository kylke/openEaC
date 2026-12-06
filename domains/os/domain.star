# SPDX-License-Identifier: Apache-2.0
# OS Domain: tasks, events, alarms and OS-wide settings (adr/0005). Built-ins
# only declare; the conditions between the declared objects are the Rules of
# rules.star (adr/0012), and the limits of a particular OS implementation are its
# Module's Rules.

load("//domains/os/settings.star", _DEFAULTS = "DEFAULTS")

def os(
        *,
        startup_hook: bool = _DEFAULTS.startup_hook,
        shutdown_hook: bool = _DEFAULTS.shutdown_hook,
        error_hook: bool = _DEFAULTS.error_hook,
        pretask_hook: bool = _DEFAULTS.pretask_hook,
        posttask_hook: bool = _DEFAULTS.posttask_hook,
        tick_us: int = _DEFAULTS.tick_us):
    """OS-wide settings: the hooks the Application implements, the tick length."""
    declare(
        "os",
        startup_hook = startup_hook,
        shutdown_hook = shutdown_hook,
        error_hook = error_hook,
        pretask_hook = pretask_hook,
        posttask_hook = posttask_hook,
        tick_us = tick_us,
    )

def task(
        *,
        name: str,
        priority: int,
        autostart: bool = False,
        events: list[str] = [],
        stack_size: int = 1024):
    """A task; higher priority is more urgent. A task with events is an extended
    task. stack_size is in bytes."""
    declare(
        "task",
        name = name,
        priority = priority,
        autostart = autostart,
        events = events,
        stack_size = stack_size,
    )

def alarm(
        *,
        name: str,
        counter: str | None = None,
        activate: str | None = None,
        set_event: str | None = None,
        task: str | None = None):
    """An alarm on a counter (default: the OS's system counter) with exactly one
    action: activate = "<task>", or set_event = "<event>" with task = "<task>"."""
    declare(
        "alarm",
        name = name,
        counter = counter,
        activate = activate,
        set_event = set_event,
        task = task,
    )
