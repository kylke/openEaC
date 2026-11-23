# SPDX-License-Identifier: Apache-2.0
# Os Module Generator (adr/0005): the EasyXMen OS share of an Application's Config.
#
# Reads the OS and Target Domains, adds what the kernel needs on every core (idle
# task, system counter, the ISR driving it), checks the kernel's limits, assigns
# ids in Config Contract order and computes every value the templates print.
# Single core for now.

load("//domains/os/settings.star", "os_settings")

IDLE_TASK = "Os_IdleTask_Core0"
SYSTEM_COUNTER = "SystemTimer_Core0"
TIMER_ISR = "Os_SysTimerIsr_Core0"
GENERATED_NAMES = [IDLE_TASK, SYSTEM_COUNTER, TIMER_ISR]

# Stack of the idle task, the system stack and the system timer ISR, in bytes.
OS_STACK_SIZE = 1024
MAX_EVENTS = 32

# Highest task priority: the ready queue's PriorityMax (one more than the highest
# priority) is a uint8 in Os_ReadyQueueManageType.
MAX_TASK_PRIORITY = 254

# Config files with content: one template each, named <file>.j2.
FILES = [
    "Os_Cfg.h",
    "Os_Cfg.c",
    "Os_Cfg_S.h",
    "Os_CfgData.h",
    "Os_Core_CfgData.h",
    "Os_Task_Cfg.h",
    "Os_Task_Cfg.c",
    "Os_Task_CfgData.h",
    "Os_Event_Cfg.h",
    "Os_Event_CfgData.h",
    "Os_Counter_Cfg.h",
    "Os_Counter_Cfg.c",
    "Os_Counter_CfgData.h",
    "Os_Alarm_Cfg.h",
    "Os_Alarm_Cfg.c",
    "Os_Alarm_CfgData.h",
    "Os_Interrupt_Cfg.h",
    "Os_Interrupt_Cfg.c",
    "Os_Interrupt_CfgData.h",
    "Os_Debug_Cfg.h",
]

# Headers the kernel includes for features this Config does not use.
EMPTY_CFGDATA = [
    "Os_Appl_CfgData.h",
    "Os_Debug_CfgData.h",
    "Os_Mprot_CfgData.h",
    "Os_Osm_CfgData.h",
    "Os_Peripheral_CfgData.h",
    "Os_ReadyQue_CfgData.h",
    "Os_Resource_CfgData.h",
    "Os_ScheduleTable_CfgData.h",
    "Os_Spinlock_CfgData.h",
    "Os_Tprot_CfgData.h",
    "Os_TrustedFunc_CfgData.h",
]

def _stack_words(obj, what, size):
    if size == 0 or size % 8 != 0:
        error(obj, "%s: stack_size must be a positive multiple of 8 bytes, got %d" % (what, size))
    return size // 4

def _events(tasks):
    names = sorted({e: None for t in tasks for e in t.events}.keys())
    if len(names) > MAX_EVENTS:
        error(tasks[0], "%d events declared; this OS supports at most %d" % (len(names), MAX_EVENTS))
    # Not hex(1 << bit): starlark-rust gives a negative number for 1 << 31.
    masks = [1]
    for _ in range(len(names) - 1):
        masks.append(masks[-1] * 2)
    return [struct(name = n, mask = hex(masks[bit]) + "U") for bit, n in enumerate(names)]

def _tasks(declared):
    for t in declared:
        if t.priority == 0:
            error(t, "task `%s`: priority 0 is reserved for the idle task" % t.name)
        if t.priority > MAX_TASK_PRIORITY:
            error(t, "task `%s`: priority %d is above %d, the highest this OS supports" % (t.name, t.priority, MAX_TASK_PRIORITY))

    # Extended tasks, then basic tasks, then idle; by name within each group.
    ordered = sorted(declared, key = lambda t: (0 if t.events else 1, t.name))
    tasks = []
    for t in ordered:
        tasks.append(struct(
            name = t.name,
            kind = "extended" if t.events else "basic",
            priority = t.priority,
            autostart = t.autostart,
            autostart_mode = "OSDEFAULTAPPMODE" if t.autostart else "OS_NULL_APPMODE",
            event_mask = " | ".join(t.events) if t.events else "0U",
            stack_words = _stack_words(t, "task `%s`" % t.name, t.stack_size),
        ))
    tasks.append(struct(
        name = IDLE_TASK,
        kind = "idle",
        priority = 0,
        autostart = True,
        autostart_mode = "OS_ALL_APPMODE",
        event_mask = "0U",
        stack_words = OS_STACK_SIZE // 4,
    ))
    return [struct(id = i, **_fields(t)) for i, t in enumerate(tasks)]

def _fields(s):
    return {k: getattr(s, k) for k in dir(s)}

def _ready_queue(tasks):
    priority_max = max([t.priority for t in tasks]) + 1
    slots = []
    for p in range(priority_max):
        size = max(1, len([t for t in tasks if t.priority == p]))
        slots.append(struct(priority = p, size = size, init = ", ".join(["OS_TASK_INVALID"] * size)))
    return priority_max, slots

def _conformance(tasks):
    extended = len([t for t in tasks if t.kind == "extended"]) > 0
    priorities = [t.priority for t in tasks]
    shared = len(priorities) != len({p: None for p in priorities})
    return "OS_%s%d" % ("ECC" if extended else "BCC", 2 if shared else 1)

def _alarms(declared):
    alarms = []
    for i, a in enumerate(sorted(declared, key = lambda a: a.name)):
        counter = a.counter if a.counter != None else SYSTEM_COUNTER
        if counter != SYSTEM_COUNTER:
            error(a, "alarm `%s`: unknown counter `%s` (available: %s)" % (a.name, counter, SYSTEM_COUNTER))
        if a.activate != None:
            action = "(void)ActivateTask(%s);" % a.activate
        else:
            action = "(void)SetEvent(%s, %s);" % (a.task, a.set_event)
        alarms.append(struct(id = i, name = a.name, counter = counter, action = action))
    return alarms

def _can_isrs(objects):
    """Category-2 ISRs of the CAN controllers the Application's ECU is connected to
    (implements(buses)), for a driver with interrupts (can_controller(rx_irq, ...))
    compiled with CanIf: each calls Can_<controller>_RxInterrupt() or _TxInterrupt().
    None in a Module Test: it has no bus, and the Target's driver is not linked."""
    roles = objects.get("implements", [])
    if not roles or "CanIf" not in modules() or module_test():
        return []
    controllers = {c.name: c for c in objects.get("can_controller", [])}
    used = sorted([controllers[n] for n in roles[0].buses.values() if n in controllers], key = lambda c: c.id)
    isrs = []
    for c in used:
        if c.rx_irq == None:
            continue
        for direction, source in [("Rx", c.rx_irq), ("Tx", c.tx_irq)]:
            name = "Can_%s_%s" % (c.name, direction)
            isrs.append(struct(
                name = name,
                body = "Os_Isr_" + name,
                source = source,
                priority = c.isr_priority,
                counter = None,
                handler = "Can_%s_%sInterrupt" % (c.name, direction),
            ))
    return isrs

def generate(objects):
    targets = objects.get("target", [])
    if not targets:
        error(None, "the Target Description does not call target()")
    target = targets[0]
    declared = objects.get("os", [])
    setting = os_settings(objects)
    declared_tasks = objects.get("task", [])
    declared_alarms = objects.get("alarm", [])

    tick_us = setting.tick_us
    clock_hz = target.system_timer_clock_hz
    if (clock_hz * tick_us) % 1000000 != 0:
        error(declared[0] if declared else target, "a tick of %d us is not a whole number of system timer cycles at %d Hz" % (tick_us, clock_hz))
    cycles = clock_hz * tick_us // 1000000
    if cycles > target.system_timer_cycles_max:
        error(declared[0] if declared else target, "a tick of %d us is %d system timer cycles at %d Hz; the timer counts at most %d (system_timer_cycles_max)" % (tick_us, cycles, clock_hz, target.system_timer_cycles_max))

    tasks = _tasks(declared_tasks)
    priority_max, ready_queue = _ready_queue(tasks)
    isrs = [struct(
        name = TIMER_ISR,
        body = "Os_Isr_SysTimer_Core0",
        source = target.system_timer_irq,
        priority = target.system_timer_isr_priority,
        counter = SYSTEM_COUNTER,
        handler = None,
    )] + _can_isrs(objects)
    isrs = [struct(id = i, stack_words = OS_STACK_SIZE // 4, **_fields(s)) for i, s in enumerate(isrs)]

    # Names this Module adds share the C namespace with declared ones.
    generated = GENERATED_NAMES + [i.name for i in isrs]
    for o in declared_tasks + declared_alarms:
        for name in [o.name] + getattr(o, "events", []):
            if name in generated:
                error(o, "name `%s` already used (generated by the Os Module)" % name)

    context = struct(
        tasks = tasks,
        extended_task_count = len([t for t in tasks if t.kind == "extended"]),
        idle_task = IDLE_TASK,
        priority_max = priority_max,
        ready_queue = ready_queue,
        conformance = _conformance(tasks),
        events = _events(declared_tasks),
        events_per_task_max = max([len(t.events) for t in declared_tasks] + [0]),
        counters = [struct(id = 0, name = SYSTEM_COUNTER, tick_ns = tick_us * 1000)],
        alarms = _alarms(declared_alarms),
        isrs = isrs,
        isr2_priority_max = max([i.priority for i in isrs]),
        hooks = struct(
            startup = setting.startup_hook,
            shutdown = setting.shutdown_hook,
            error = setting.error_hook,
            pretask = setting.pretask_hook,
            posttask = setting.posttask_hook,
        ),
        system_timer_clock_hz = clock_hz,
        tick_us = tick_us,
        system_timer_reload = cycles,
        system_stack_words = OS_STACK_SIZE // 4,
        fpu = target.fpu,
    )

    files = {f: (f + ".j2", context) for f in FILES}
    for f in EMPTY_CFGDATA:
        files[f] = ("empty_CfgData.h.j2", struct(guard = f[:-2].upper() + "_H"))
    return files
