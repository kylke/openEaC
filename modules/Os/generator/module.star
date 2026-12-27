# SPDX-License-Identifier: Apache-2.0
# Os Module Generator (adr/0005): the EasyXMen OS share of an Application's Config.
#
# Reads the OS and Target Domains, and the Communication Domain for the CAN
# controllers' ISRs. Adds what the kernel needs on every core (idle task, system
# counter, the ISR driving it), assigns ids in Config Contract order and computes
# every value the templates print. The kernel's limits are the Module's Rules
# (rules.star); both read kernel.star. Single core.

load("//domains/os/settings.star", "os_settings")
load(":kernel.star", "IDLE_TASK", "OS_STACK_SIZE", "SYSTEM_COUNTER", "TIMER_ISR", "can_isrs", "tick_cycles")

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

def _events(tasks):
    names = sorted({e: None for t in tasks for e in t.events}.keys())
    # Not hex(1 << bit): starlark-rust gives a negative number for 1 << 31.
    masks = [1]
    for _ in range(len(names) - 1):
        masks.append(masks[-1] * 2)
    return [struct(name = n, mask = hex(masks[bit]) + "U") for bit, n in enumerate(names)]

def _tasks(declared):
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
            stack_words = t.stack_size // 4,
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
        if a.activate != None:
            action = "(void)ActivateTask(%s);" % a.activate
        else:
            action = "(void)SetEvent(%s, %s);" % (a.task, a.set_event)
        alarms.append(struct(id = i, name = a.name, counter = counter, action = action))
    return alarms

def _generate(objects):
    target = objects.target[0]
    setting = os_settings(objects)
    declared_tasks = objects.task
    declared_alarms = objects.alarm

    tick_us = setting.tick_us
    clock_hz = target.system_timer_clock_hz
    cycles = tick_cycles(target, tick_us)

    tasks = _tasks(declared_tasks)
    priority_max, ready_queue = _ready_queue(tasks)
    isrs = [struct(
        name = TIMER_ISR,
        body = "Os_Isr_SysTimer_Core0",
        source = target.system_timer_irq,
        priority = target.system_timer_isr_priority,
        counter = SYSTEM_COUNTER,
        handler = None,
    )] + can_isrs(objects)
    isrs = [struct(id = i, stack_words = OS_STACK_SIZE // 4, **_fields(s)) for i, s in enumerate(isrs)]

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

generator(reads = ["target", "os", "task", "alarm", "implements", "can_controller"], generate = _generate)
