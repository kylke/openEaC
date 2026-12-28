# SPDX-License-Identifier: Apache-2.0
# OS Domain: Rules between the declared tasks, events and alarms (adr/0012).
# Limits of a particular OS implementation are its Module's Rules.

def _os_once(objects):
    if len(objects.os) > 1:
        error(objects.os[1], "os() called more than once")

rule(name = "os-once", reads = ["os"], check = _os_once)

def _tick_positive(objects):
    for s in objects.os:
        if s.tick_us <= 0:
            error(s, "tick_us must be positive, got %d" % s.tick_us)

rule(name = "tick-positive", reads = ["os"], check = _tick_positive)

def _task_values_not_negative(objects):
    for t in objects.task:
        if t.priority < 0:
            error(t, "task `%s`: priority must not be negative" % t.name)
        if t.stack_size < 0:
            error(t, "task `%s`: stack_size must not be negative" % t.name)

rule(name = "task-values-not-negative", reads = ["task"], check = _task_values_not_negative)

def _names(objects):
    """(name, object) of every task, alarm and event (once, at its first task):
    each becomes a C identifier in one namespace."""
    names = [(t.name, t) for t in objects.task] + [(a.name, a) for a in objects.alarm]
    events = []
    for t in objects.task:
        for e in t.events:
            if e not in events:
                names.append((e, t))
                events.append(e)
    return names

# The words C keeps for itself, with GCC's: no name can be one of them.
C_KEYWORDS = [
    "asm", "auto", "break", "case", "char", "const", "continue", "default", "do",
    "double", "else", "enum", "extern", "float", "for", "goto", "if", "inline", "int",
    "long", "register", "restrict", "return", "short", "signed", "sizeof", "static",
    "struct", "switch", "typedef", "typeof", "union", "unsigned", "void", "volatile",
    "while",
]

def _names_c_identifiers(objects):
    for name, obj in _names(objects):
        if not is_c_identifier(name):
            error(obj, "name `%s` is not a C identifier" % name)
        elif name in C_KEYWORDS:
            error(obj, "name `%s` is a C keyword" % name)

rule(name = "names-c-identifiers", reads = ["task", "alarm"], check = _names_c_identifiers)

def _names_unique(objects):
    declared_at = {}
    for name, obj in _names(objects):
        if name in declared_at:
            error(obj, "name `%s` already used (declared at %s)" % (name, declared_at[name]))
        else:
            declared_at[name] = obj.location

rule(name = "names-unique", reads = ["task", "alarm"], check = _names_unique)

def _event_listed_once(objects):
    for t in objects.task:
        own = []
        for e in t.events:
            if e in own:
                error(t, "task `%s` lists event `%s` twice" % (t.name, e))
            own.append(e)

rule(name = "event-listed-once", reads = ["task"], check = _event_listed_once)

def _well_formed(a):
    """Whether alarm a has exactly one action: activate, or set_event with task."""
    if a.activate != None:
        return a.set_event == None and a.task == None
    return a.set_event != None and a.task != None

def _alarm_one_action(objects):
    for a in objects.alarm:
        if a.set_event != None and a.task == None:
            error(a, "alarm `%s`: set_event needs task" % a.name)
        elif not _well_formed(a):
            error(a, "alarm `%s`: give either activate, or set_event with task" % a.name)

rule(name = "alarm-one-action", reads = ["alarm"], check = _alarm_one_action)

def _alarm_task_declared(objects):
    tasks = [t.name for t in objects.task]
    for a in objects.alarm:
        target = a.activate if a.activate != None else a.task
        if _well_formed(a) and target not in tasks:
            error(a, "alarm `%s`: unknown task `%s`" % (a.name, target))

rule(name = "alarm-task-declared", reads = ["alarm", "task"], check = _alarm_task_declared)

def _alarm_event_of_task(objects):
    # Only an extended task, one with events, waits for an event.
    by_name = {t.name: t for t in objects.task}
    for a in objects.alarm:
        if _well_formed(a) and a.set_event != None and a.task in by_name:
            if a.set_event not in by_name[a.task].events:
                error(a, "alarm `%s`: task `%s` has no event `%s`" % (a.name, a.task, a.set_event))

rule(name = "alarm-event-of-task", reads = ["alarm", "task"], check = _alarm_event_of_task)
