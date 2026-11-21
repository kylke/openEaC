# SPDX-License-Identifier: Apache-2.0
"""Black-box Tests of this repository's ECU Applications. ctest (blackbox/
CMakeLists.txt) sets EAC_TESTBED_DIR (the testbed/ sources) and EAC_APPS_DIR (the built
Applications)."""
import os
import sys

import pytest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from harness import Ecu, RestOfBus, load_network  # noqa: E402

SIM_DIR = os.environ.get("EAC_TESTBED_DIR", os.path.join(os.path.dirname(__file__), "..", ".."))
APPS_DIR = os.environ.get("EAC_APPS_DIR", os.path.join(SIM_DIR, "build", "mps2-an386", "apps"))


@pytest.fixture(scope="session")
def body():
    """The OEM's Network Description."""
    return load_network(os.path.join(SIM_DIR, "networks", "oem", "body.star"), "BODY")


@pytest.fixture(scope="session")
def door_network():
    """The body network as the Door's supplier extends it: what the Door implements."""
    return load_network(os.path.join(SIM_DIR, "networks", "door-supplier", "door.star"), "DOOR")


def ecu_application(name, buses):
    """An ECU Application of this repository; buses: bus name -> CAN controller id
    (its implements(buses), through the Target Description)."""
    directory = os.path.join(APPS_DIR, name)
    return Ecu(
        run=os.path.join(directory, f"{name}-run"),
        channels={bus: os.path.join(directory, f"{name}.can{controller}.sock") for bus, controller in buses.items()},
    )


@pytest.fixture
def door():
    with ecu_application("door", {"Body": 0}) as ecu:
        yield ecu


@pytest.fixture
def bcm(door_network, door):
    """The Bcm, the rest of the body network around the Door."""
    rest = RestOfBus(door_network, "Door", door.channels).start()
    yield rest
    rest.stop()
