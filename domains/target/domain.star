# SPDX-License-Identifier: Apache-2.0
# Target Domain: facts about the board, declared once in a Target Description (adr/0005).

def target(
        *,
        system_timer_irq: str,
        system_timer_clock_hz: int,
        system_timer_isr_priority: int,
        system_timer_cycles_max: int,
        isr_priority_max: int,
        fpu: bool = False):
    """The board: system timer interrupt source (a Port symbol) and clock, the
    logical priority of its ISR (1 lowest), and whether C code uses the FPU.
    system_timer_cycles_max: the most timer cycles one OS tick can last (the
    timer's reload register). isr_priority_max: the highest logical priority a
    category-2 ISR can have (the Port masks them all below the CPU's top level)."""
    declare(
        "target",
        system_timer_irq = system_timer_irq,
        system_timer_clock_hz = system_timer_clock_hz,
        system_timer_isr_priority = system_timer_isr_priority,
        system_timer_cycles_max = system_timer_cycles_max,
        isr_priority_max = isr_priority_max,
        fpu = fpu,
    )

def can_controller(
        *,
        name: str,
        id: int,
        transmit_object: int,
        receive_object: int,
        rx_irq: str | None = None,
        tx_irq: str | None = None,
        isr_priority: int | None = None):
    """A CAN controller of the board, as its CAN driver numbers it: the controller
    id, the hardware object the CAN Interface transmits with (HTH) and the one it
    receives with (HRH, which accepts every frame: CanIf filters in software).
    rx_irq, tx_irq: the interrupt sources (MCU Layer symbols) of a driver that
    receives and transmits in interrupts, at logical priority isr_priority (1
    lowest): the Os Module then installs category-2 ISRs that call the driver's
    Can_<name>_RxInterrupt() and Can_<name>_TxInterrupt()."""
    declare(
        "can_controller",
        name = name,
        id = id,
        transmit_object = transmit_object,
        receive_object = receive_object,
        rx_irq = rx_irq,
        tx_irq = tx_irq,
        isr_priority = isr_priority,
    )

# Can_HwHandleType is uint16 (Integration Glue, Can_GeneralTypes.h) and CanIf
# keeps 0xFFFF for "no hardware object" (CANIF_HOHID_INVALID).
HARDWARE_OBJECT_MAX = 65534

def _check(objects):
    targets = objects.get("target", [])
    for t in targets:
        if t.role == "config":
            error(t, "target() belongs in the Target Description, not in a Config Source")
        if t.system_timer_clock_hz <= 0:
            error(t, "system_timer_clock_hz must be positive, got %d" % t.system_timer_clock_hz)
        if t.system_timer_cycles_max < 1:
            error(t, "system_timer_cycles_max must be positive, got %d" % t.system_timer_cycles_max)
        if t.isr_priority_max < 1:
            error(t, "isr_priority_max must be at least 1, got %d" % t.isr_priority_max)
        if t.system_timer_isr_priority < 1 or t.system_timer_isr_priority > t.isr_priority_max:
            error(t, "system_timer_isr_priority must be 1 to %d (isr_priority_max), got %d" % (t.isr_priority_max, t.system_timer_isr_priority))
    if len(targets) > 1:
        error(targets[1], "target() called more than once")
    isr_priority_max = targets[0].isr_priority_max if targets else None

    controllers = objects.get("can_controller", [])
    seen = {}
    ids = {}
    hardware_objects = {}  # handle -> where: HOHs are numbered across the whole driver
    for c in controllers:
        if c.role == "config":
            error(c, "can_controller() belongs in the Target Description, not in a Config Source")
        if not is_c_identifier(c.name):
            error(c, "can_controller `%s`: the name must be a C identifier" % c.name)
        if c.name in seen:
            error(c, "can_controller `%s` already declared (at %s)" % (c.name, seen[c.name]))
        seen[c.name] = c.location
        if c.id < 0 or c.id > 255:
            error(c, "can_controller `%s`: id must be 0 to 255" % c.name)
        if c.id in ids:
            error(c, "can_controller `%s`: id %d already used by `%s` (at %s)" % (c.name, c.id, ids[c.id].name, ids[c.id].location))
        ids[c.id] = c
        if c.transmit_object == c.receive_object:
            error(c, "can_controller `%s`: transmit_object and receive_object must be different handles" % c.name)
        for what, handle in [("transmit_object", c.transmit_object), ("receive_object", c.receive_object)]:
            if handle < 0 or handle > HARDWARE_OBJECT_MAX:
                error(c, "can_controller `%s`: %s must be 0 to %d (Can_HwHandleType), got %d" % (c.name, what, HARDWARE_OBJECT_MAX, handle))
        for handle in [c.transmit_object, c.receive_object]:
            if handle in hardware_objects:
                other = hardware_objects[handle]
                error(c, "can_controller `%s`: hardware object %d already used by `%s` (at %s)" % (c.name, handle, other.name, other.location))
            hardware_objects[handle] = c
        interrupts = [c.rx_irq != None, c.tx_irq != None, c.isr_priority != None]
        if any(interrupts) and not all(interrupts):
            error(c, "can_controller `%s`: rx_irq, tx_irq and isr_priority go together" % c.name)
        if c.isr_priority != None and c.isr_priority < 1:
            error(c, "can_controller `%s`: isr_priority must be at least 1" % c.name)
        if c.isr_priority != None and isr_priority_max != None and c.isr_priority > isr_priority_max:
            error(c, "can_controller `%s`: isr_priority must be at most %d (isr_priority_max), got %d" % (c.name, isr_priority_max, c.isr_priority))
