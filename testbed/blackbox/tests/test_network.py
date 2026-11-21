# SPDX-License-Identifier: Apache-2.0
"""Networks read in Python with the Config Generator's Starlark engine."""
import os

import pytest
import starlark

from conftest import SIM_DIR
from harness import load_network


def test_body_is_plain_data(body):
    assert list(body.buses) == ["Body"]
    assert body.ecus == ["Door", "Bcm"]
    assert [f["name"] for f in body.sent_by("Door")] == ["DoorStatus", "DoorWindow"]
    assert body.frame_of["LockRequest"]["id"] == 0x200
    temp = body.signals["DoorTemp"]
    assert (temp["start_bit"], temp["bits"], temp["byte_order"], temp["signed"], temp["init"]) == (24, 8, "little", True, -40)
    assert list(temp["receivers"]) == ["Bcm"]
    assert temp["conversion"] == {"kind": "linear", "factor": 1, "offset": 0, "unit": "degC"}
    assert body.frames["BcmCommand"]["pdu"]["send"] == "mixed"


def test_the_door_supplier_extends_the_body_network(body, door_network):
    assert door_network.contributors == ["oem", "door-supplier"]
    lock = door_network.signals["LockRequest"]["receivers"]["Door"]
    assert lock["timeout_ms"] == 200 and lock["filled"] == {"timeout_ms": "door-supplier"}
    assert body.signals["LockRequest"]["receivers"]["Door"]["timeout_ms"] is None


def test_a_broken_network_fails_at_its_line(tmp_path):
    network_star = os.path.abspath(os.path.join(SIM_DIR, "..", "domains", "communication", "network.star"))
    broken = tmp_path / "broken.star"
    broken.write_text(
        f'load("{network_star}", "bus", "frame", "network", "signal")\n'
        'NET = network(language = 1, contributor = "oem", buses = [bus(name = "Body")], ecus = ["Door"], frames = [\n'
        '    frame(name = "Status", bus = "Body", id = 0x120, sender = "Door", period_ms = 10, signals = [\n'
        '        signal(name = "A", start_bit = 0, bits = 4),\n'
        '        signal(name = "B", start_bit = 2, bits = 4),\n'
        "    ]),\n"
        "])\n"
    )
    with pytest.raises(starlark.StarlarkError) as error:
        load_network(str(broken), "NET")
    assert f"{broken}:3, in <module>" in str(error.value)
    assert "signal `B`: overlaps signal `A` in frame `Status`" in str(error.value)
