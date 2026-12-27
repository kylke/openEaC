# SPDX-License-Identifier: Apache-2.0
# Os Module: what the EasyXMen kernel adds to an Application and its limits, read
# by the Module's Rules (rules.star) and its Module Generator (module.star).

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

def tick_cycles(target, tick_us):
    """System timer cycles in one OS tick (rounded down)."""
    return target.system_timer_clock_hz * tick_us // 1000000

def can_isrs(objects):
    """Category-2 ISRs of the CAN controllers the Application's ECU is connected to
    (implements(buses)), for a driver with interrupts (can_controller(tx_irq, ...))
    compiled with CanIf: each calls Can_<controller>_RxInterrupt() or _TxInterrupt().
    With them, the ISR of the timer that ends a Step (target(step_timer_irq),
    adr/0013), one for all controllers: it calls Can_StepInterrupt(), in which a
    controller without rx_irq receives.
    None in a Module Test: it has no bus, and the Target's driver is not linked.
    objects: reads implements, can_controller and target."""
    roles = objects.implements
    if not roles or "CanIf" not in modules() or module_test():
        return []
    controllers = {c.name: c for c in objects.can_controller}
    used = sorted([controllers[n] for n in roles[0].buses.values() if n in controllers], key = lambda c: c.id)
    isrs = []
    for c in used:
        for direction, source in [("Rx", c.rx_irq), ("Tx", c.tx_irq)]:
            if source == None:
                continue
            name = "Can_%s_%s" % (c.name, direction)
            isrs.append(struct(
                name = name,
                body = "Os_Isr_" + name,
                source = source,
                priority = c.isr_priority,
                counter = None,
                handler = "Can_%s_%sInterrupt" % (c.name, direction),
            ))
    for t in objects.target[:1]:
        if isrs and t.step_timer_irq != None:
            isrs.append(struct(
                name = "Can_Step",
                body = "Os_Isr_Can_Step",
                source = t.step_timer_irq,
                priority = t.step_timer_isr_priority,
                counter = None,
                handler = "Can_StepInterrupt",
            ))
    return isrs
