# SPDX-License-Identifier: Apache-2.0
# OS Domain: tasks, events, alarms and OS-wide settings (adr/0005).
# Rules here are about the declared objects among themselves; limits of a
# particular OS implementation belong to its Module Generator.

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
    if set_event != None and task == None:
        error(None, "alarm `%s`: set_event needs task" % name)
    if (activate == None) == (set_event == None) or (activate != None and task != None):
        error(None, "alarm `%s`: give either activate, or set_event with task" % name)
    declare(
        "alarm",
        name = name,
        counter = counter,
        activate = activate,
        set_event = set_event,
        task = task,
    )

def _check(objects):
    settings = objects.get("os", [])
    tasks = objects.get("task", [])
    alarms = objects.get("alarm", [])

    if len(settings) > 1:
        error(settings[1], "os() called more than once")
    for s in settings:
        if s.tick_us <= 0:
            error(s, "tick_us must be positive, got %d" % s.tick_us)
    for t in tasks:
        if t.priority < 0:
            error(t, "task `%s`: priority must not be negative" % t.name)
        if t.stack_size < 0:
            error(t, "task `%s`: stack_size must not be negative" % t.name)

    # Every name becomes a C identifier in one namespace.
    declared_at = {}

    def claim(name, obj):
        if not is_c_identifier(name):
            error(obj, "name `%s` is not a C identifier" % name)
        if name in declared_at:
            error(obj, "name `%s` already used (declared at %s)" % (name, declared_at[name]))
        declared_at[name] = obj.location

    for t in tasks:
        claim(t.name, t)
    for a in alarms:
        claim(a.name, a)
    for t in tasks:
        own = []
        for e in t.events:
            if e in own:
                error(t, "task `%s` lists event `%s` twice" % (t.name, e))
            own.append(e)
    claimed_events = []
    for t in tasks:
        for e in t.events:
            if e not in claimed_events:
                claim(e, t)
                claimed_events.append(e)

    by_name = {t.name: t for t in tasks}
    for a in alarms:
        target = a.activate if a.activate != None else a.task
        if target not in by_name:
            error(a, "alarm `%s`: unknown task `%s`" % (a.name, target))
        if a.set_event != None and a.set_event not in by_name[target].events:
            error(a, "alarm `%s`: task `%s` has no event `%s`" % (a.name, target, a.set_event))
