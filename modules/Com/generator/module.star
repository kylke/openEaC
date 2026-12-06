# SPDX-License-Identifier: Apache-2.0
# Com Module Generator (adr/0005): the EasyXMen COM share of an Application's
# Config. See ../README.md for how each AUTOSAR parameter maps to the Config
# Source.
#
# Reads the Communication Domain through PduR's ecu_frames: the PDU of each Frame
# the ECU sends is a Tx I-PDU, of each Frame it receives an Rx I-PDU, with the
# same ids as in PduR and CanIf. Signal timeouts are those of the ECU's receivers
# in the network; receive() adds the software's notifications and reaction.
#
# Signals are numbered per direction, Frame by Frame. One Rx and one Tx main
# function, one Rx and one Tx I-PDU group, one partition.

load("@PduR", "ECU_FRAMES_READS", "ecu_frames")
load("//domains/communication/network.star", "signal_bits")
load("//domains/communication/settings.star", "communication_settings")
load("//domains/development/settings.star", "development_policy")

FILES = ["Com_Cfg.h", "Com_Cfg.c", "Com_PBcfg.h", "Com_PBcfg.c"]

# I-PDU group ids (Com_IpduGroupStart).
RX_GROUP = 0
TX_GROUP = 1

# Runtime value buffers by C type: (name in Com's symbols, name in its macros,
# C type, bytes per value).
BUFFERS = {
    "bool": ("Bool", "BOOL", "boolean", 1),
    "8": ("8Bit", "8BIT", "uint8", 1),
    "16": ("Bit16", "16BIT", "uint16", 2),
    "32": ("32Bit", "32BIT", "uint32", 4),
    "64": ("64Bit", "64BIT", "uint64", 8),
}

def _buffer_kind(s):
    if s.bits == 1 and not s.signed:
        return "bool"
    for width in [8, 16, 32, 64]:
        if s.bits <= width:
            return str(width)
    fail("unreachable")

def _com_type(s):
    kind = _buffer_kind(s)
    if kind == "bool":
        return "COM_BOOLEAN"
    return "COM_%sINT%s" % ("S" if s.signed else "U", kind)

def _mask(bits):
    """The bits lowest bits set. Not (1 << bits) - 1: starlark-rust gives a negative
    number when a shift result falls between 2^31 and 2^32."""
    value = 1
    for _ in range(bits):
        value = value * 2
    return value - 1

def _bits(s):
    """Frame bit numbers of the Signal object s, least significant first: the
    network model's own signal_bits(), the one its overlap checks use."""
    return signal_bits({"start_bit": s.start_bit, "bits": s.bits, "byte_order": s.byte_order})

def _pack(f, values):
    """The bytes of the PDU of Frame f with each Signal at its value (default: init)."""
    data = [0] * f.length
    for s in f.signals:
        raw = values.get(s.name, s.init) & _mask(s.bits)
        for i, b in enumerate(_bits(s)):
            if (raw >> i) & 1:
                data[b // 8] = data[b // 8] | (1 << (b % 8))
    return data

def cycle_counts(frames):
    """Every value Com keeps in main function periods, by key: the period of each
    Tx I-PDU that has one ("period:<pdu>"), the timeout of each Rx Signal the ECU
    monitors ("timeout:<signal>"). The generator converts only these, and Com's
    Rule cycles-fit checks each one fits in 16 bits. frames: ecu_frames()."""
    counts = {}
    if not frames:
        return counts
    for f in frames.tx:
        if f.period_ms != None:
            counts["period:" + f.pdu] = struct(at = f, what = "pdu `%s`: period_ms" % f.pdu, ms = f.period_ms)
    for f in frames.rx:
        for s in f.signals:
            if frames.ecu in s.timeout_ms:
                counts["timeout:" + s.name] = struct(at = s, what = "signal `%s`: timeout_ms" % s.name, ms = s.timeout_ms[frames.ecu])
    return counts

def _cycles(ms, period):
    """ms in main function periods. The Communication Domain's Rules make ms a
    positive multiple of the period; Com's Rule cycles-fit keeps it within 16 bits."""
    return ms // period

def _c_value(s, kind):
    """The init value as Com stores it: two's complement in the buffer's width."""
    if kind == "bool":
        return "TRUE" if s.init else "FALSE"
    width = int(kind)
    raw = s.init & _mask(width)
    return hex(raw) + ("ULL" if width == 64 else "u")

def _generate(objects):
    # PduR is in Com's depends (module.toml): always configured with it.
    frames = ecu_frames(objects)
    tx_frames = frames.tx if frames else []
    rx_frames = frames.rx if frames else []
    policy = development_policy(objects)
    period = communication_settings(objects).main_period_ms
    receive = {r.signal: r for r in objects.receive}
    counts = cycle_counts(frames)

    # Value buffers: Rx Signals first, then Tx Signals, by type.
    buffers = {k: [] for k in BUFFERS}

    def signal_entry(s, ipdu):
        kind = _buffer_kind(s)
        lsb = s.start_bit
        pos = lsb % 8
        entry = struct(
            name = s.name,
            ipdu = ipdu,
            type = _com_type(s),
            endianness = "COM_LITTLE_ENDIAN" if s.byte_order == "little" else "COM_BIG_ENDIAN",
            bits = s.bits,
            lsb_byte = lsb // 8,
            pos_in_byte = pos,
            byte_length = (pos + s.bits + 7) // 8,
            buffer = BUFFERS[kind][0],
            buffer_index = len(buffers[kind]),
        )
        buffers[kind].append(struct(signal = s.name, value = _c_value(s, kind)))
        return entry

    # Com emits its Rx I-PDUs, then its Tx I-PDUs: that order gives their handles.
    for n, f in enumerate(rx_frames + tx_frames):
        if f.com_ipdu != n:
            fail("Com: I-PDU `%s` would get handle %d, ecu_frames says %d" % (f.pdu, n, f.com_ipdu))

    rx_signals = []
    rx_ipdus = []
    timeouts = []
    offset = 0
    for j, f in enumerate(rx_frames):
        first = len(rx_signals)
        first_timeout = len(timeouts)
        for s in f.signals:
            r = receive.get(s.name)
            entry = signal_entry(s, j)
            rx_signals.append(struct(
                base = entry,
                notify = r.notify if r else None,
            ))
            counted = counts.get("timeout:" + s.name)
            if counted != None:
                timeouts.append(struct(
                    signal = len(rx_signals) - 1,
                    name = s.name,
                    cycles = _cycles(counted.ms, period),
                    action = "COM_TIMEOUT_ACTION_REPLACE" if r and r.on_timeout == "init" else "COM_TIMEOUT_ACTION_NONE",
                    notify = r.timeout_notify if r else None,
                ))
        own = timeouts[first_timeout:]
        rx_ipdus.append(struct(
            name = f.pdu,
            length = f.length,
            buffer_offset = offset,
            signals_start = first,
            signals_end = len(rx_signals),
            timeout_start = first_timeout if own else None,
            timeout_end = len(timeouts) if own else 0,
            # I-PDU deadline monitoring: the shortest timeout of its Signals.
            dm_cycles = min([t.cycles for t in own]) if own else 0,
            init = _pack(f, {}),
        ))
        offset += f.length
    rx_buffer_size = offset

    tx_signals = []
    tx_ipdus = []
    periods = []
    offset = 0
    for i, f in enumerate(tx_frames):
        first = len(tx_signals)
        for s in f.signals:
            tx_signals.append(struct(
                base = signal_entry(s, i),
                transfer = "COM_PENDING" if f.send == "periodic" else "COM_TRIGGERED_ON_CHANGE",
            ))
        mode = {
            "periodic": "COM_TX_MODE_PERIODIC",
            "on_change": "COM_TX_MODE_DIRECT_WITHOUT_REPETITION",
            "mixed": "COM_TX_MODE_MIXED_WITHOUT_REPETITION",
        }[f.send]
        period_ref = 0
        counted = counts.get("period:" + f.pdu)
        if counted != None:
            period_ref = len(periods)
            periods.append(struct(
                pdu = f.pdu,
                cycles = _cycles(counted.ms, period),
            ))
        tx_ipdus.append(struct(
            name = f.pdu,
            length = f.length,
            buffer_offset = offset,
            signals_start = first,
            signals_end = len(tx_signals),
            pdur_src = f.pdur_src,  # PduR source Pdu of the route Com -> CanIf
            mode = mode,
            mode_ref = period_ref,
            init = _pack(f, {}),
        ))
        offset += f.length
    tx_buffer_size = offset

    notifications = sorted({x.notify: True for x in rx_signals if x.notify}.keys())
    timeout_notifications = sorted({t.notify: True for t in timeouts if t.notify}.keys())

    context = struct(
        dev_error_detect = policy.error_detection,
        version_info_api = policy.version_info_apis,
        main_period_ms = period,
        rx_ipdus = rx_ipdus,
        tx_ipdus = tx_ipdus,
        rx_signals = rx_signals,
        tx_signals = tx_signals,
        rx_buffer_size = rx_buffer_size,
        tx_buffer_size = tx_buffer_size,
        buffers = [struct(
            kind = k,
            name = BUFFERS[k][0],
            macro = BUFFERS[k][1],
            c_type = BUFFERS[k][2],
            size = len(buffers[k]),
            bytes = len(buffers[k]) * BUFFERS[k][3],
            values = buffers[k],
        ) for k in ["bool", "8", "16", "32", "64"]],
        timeouts = timeouts,
        periods = periods,
        signal_notification = any([x.notify != None for x in rx_signals]),
        timeout_notification = any([t.notify != None for t in timeouts]),
        timeout_replace = any([t.action == "COM_TIMEOUT_ACTION_REPLACE" for t in timeouts]),
        signed = any([x.base.type.startswith("COM_SINT") for x in rx_signals + tx_signals]),
        notifications = notifications,
        timeout_notifications = timeout_notifications,
        rx_group = RX_GROUP,
        tx_group = TX_GROUP,
    )
    return {f: (f + ".j2", context) for f in FILES}

generator(reads = ECU_FRAMES_READS + ["development", "communication", "receive"], generate = _generate)
