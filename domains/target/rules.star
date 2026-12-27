# SPDX-License-Identifier: Apache-2.0
# Target Domain: Rules on the Target Description (adr/0012).

load(":domain.star", "HARDWARE_OBJECT_MAX")

def _in_target_description(objects):
    for o in objects.target + objects.can_controller:
        if o.role == "config":
            error(o, "%s() belongs in the Target Description, not in a Config Source" % o.kind)

rule(name = "in-target-description", reads = ["target", "can_controller"], check = _in_target_description)

def _target_once(objects):
    if len(objects.target) > 1:
        error(objects.target[1], "target() called more than once")

rule(name = "target-once", reads = ["target"], check = _target_once)

def _system_timer(objects):
    for t in objects.target:
        if t.system_timer_clock_hz <= 0:
            error(t, "system_timer_clock_hz must be positive, got %d" % t.system_timer_clock_hz)
        if t.system_timer_cycles_max < 1:
            error(t, "system_timer_cycles_max must be positive, got %d" % t.system_timer_cycles_max)

rule(name = "system-timer-positive", reads = ["target"], check = _system_timer)

def _isr_priorities(objects):
    for t in objects.target:
        if t.isr_priority_max < 1:
            error(t, "isr_priority_max must be at least 1, got %d" % t.isr_priority_max)
        elif t.system_timer_isr_priority < 1 or t.system_timer_isr_priority > t.isr_priority_max:
            error(t, "system_timer_isr_priority must be 1 to %d (isr_priority_max), got %d" % (t.isr_priority_max, t.system_timer_isr_priority))

rule(name = "timer-isr-priority-range", reads = ["target"], check = _isr_priorities)

def _step_timer(objects):
    for t in objects.target:
        if (t.step_timer_irq == None) != (t.step_timer_isr_priority == None):
            error(t, "step_timer_irq and step_timer_isr_priority go together")
        elif t.step_timer_irq != None and (t.step_timer_isr_priority < 1 or t.step_timer_isr_priority > t.isr_priority_max):
            error(t, "step_timer_isr_priority must be 1 to %d (isr_priority_max), got %d" % (t.isr_priority_max, t.step_timer_isr_priority))

rule(name = "step-timer", reads = ["target"], check = _step_timer)

def _controller_names(objects):
    seen = {}
    for c in objects.can_controller:
        if not is_c_identifier(c.name):
            error(c, "can_controller `%s`: the name must be a C identifier" % c.name)
        if c.name in seen:
            error(c, "can_controller `%s` already declared (at %s)" % (c.name, seen[c.name]))
        else:
            seen[c.name] = c.location

rule(name = "controller-names", reads = ["can_controller"], check = _controller_names)

def _controller_ids(objects):
    ids = {}
    for c in objects.can_controller:
        if c.id < 0 or c.id > 255:
            error(c, "can_controller `%s`: id must be 0 to 255" % c.name)
        if c.id in ids:
            error(c, "can_controller `%s`: id %d already used by `%s` (at %s)" % (c.name, c.id, ids[c.id].name, ids[c.id].location))
        else:
            ids[c.id] = c

rule(name = "controller-ids", reads = ["can_controller"], check = _controller_ids)

def _hardware_objects(objects):
    used = {}  # handle -> controller: HOHs are numbered across the whole driver
    for c in objects.can_controller:
        if c.transmit_object == c.receive_object:
            error(c, "can_controller `%s`: transmit_object and receive_object must be different handles" % c.name)
        for what, handle in [("transmit_object", c.transmit_object), ("receive_object", c.receive_object)]:
            if handle < 0 or handle > HARDWARE_OBJECT_MAX:
                error(c, "can_controller `%s`: %s must be 0 to %d (Can_HwHandleType), got %d" % (c.name, what, HARDWARE_OBJECT_MAX, handle))
        for handle in [c.transmit_object, c.receive_object]:
            if handle in used and used[handle].name != c.name:
                other = used[handle]
                error(c, "can_controller `%s`: hardware object %d already used by `%s` (at %s)" % (c.name, handle, other.name, other.location))
            used[handle] = c

rule(name = "hardware-objects", reads = ["can_controller"], check = _hardware_objects)

def _controller_interrupts(objects):
    isr_priority_max = objects.target[0].isr_priority_max if objects.target else None
    for c in objects.can_controller:
        if (c.tx_irq == None) != (c.isr_priority == None) or (c.rx_irq != None and c.tx_irq == None):
            error(c, "can_controller `%s`: tx_irq and isr_priority go together, and rx_irq needs them" % c.name)
        elif c.tx_irq != None and c.rx_irq == None and objects.target and objects.target[0].step_timer_irq == None:
            error(c, "can_controller `%s`: without rx_irq, it receives in the step timer's interrupt, and target() has no step_timer_irq" % c.name)
        if c.isr_priority != None and c.isr_priority < 1:
            error(c, "can_controller `%s`: isr_priority must be at least 1" % c.name)
        if c.isr_priority != None and isr_priority_max != None and c.isr_priority > isr_priority_max:
            error(c, "can_controller `%s`: isr_priority must be at most %d (isr_priority_max), got %d" % (c.name, isr_priority_max, c.isr_priority))

rule(name = "controller-interrupts", reads = ["can_controller", "target"], check = _controller_interrupts)
