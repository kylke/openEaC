# SPDX-License-Identifier: Apache-2.0
# Com Module: its Rules (adr/0012).

load("@PduR", "ECU_FRAMES_READS", "ecu_frames")
load("//domains/communication/settings.star", "communication_settings")

# The most main function periods a timeout or a transmission period counts:
# Com keeps them in 16 bits.
MAX_CYCLES = 0xFFFF

def _sends_and_receives(objects):
    # Upstream Com does not compile without Rx or without Tx I-PDUs.
    frames = ecu_frames(objects)
    if frames and (not frames.tx or not frames.rx):
        error(objects.implements[0], "Com needs at least one Frame that `%s` sends and one it receives (not supported yet: an ECU that only sends or only receives)" % frames.ecu)

rule(name = "sends-and-receives", reads = ECU_FRAMES_READS, check = _sends_and_receives)

def _cycles_fit(objects):
    frames = ecu_frames(objects)
    if not frames:
        return
    period = communication_settings(objects).main_period_ms
    counted = [(f, "pdu `%s`: period_ms" % f.pdu, f.period_ms) for f in frames.tx if f.period_ms != None]
    for f in frames.rx:
        for s in f.signals:
            if frames.ecu in s.timeout_ms:
                counted.append((s, "signal `%s`: timeout_ms" % s.name, s.timeout_ms[frames.ecu]))
    for at, what, ms in counted:
        if ms // period > MAX_CYCLES:
            error(at, "%s (%d ms) is more than %d main function periods" % (what, ms, MAX_CYCLES))

rule(name = "cycles-fit", reads = ECU_FRAMES_READS + ["communication"], check = _cycles_fit)
