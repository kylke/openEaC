# SPDX-License-Identifier: Apache-2.0
"""Network Descriptions read in Python with the Config Generator's Starlark engine."""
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
    assert body.signals["DoorTemp"] == {
        "name": "DoorTemp", "start_bit": 24, "bits": 8, "byte_order": "little",
        "signed": True, "init": -40, "receivers": ["Bcm"],
    }


def test_a_broken_network_fails_at_its_line(tmp_path):
    network_star = os.path.abspath(os.path.join(SIM_DIR, "..", "domains", "communication", "network.star"))
    broken = tmp_path / "broken.star"
    broken.write_text(
        f'load("{network_star}", "bus", "frame", "network", "signal")\n'
        'NET = network(buses = [bus(name = "Body")], ecus = ["Door"], frames = [\n'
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
