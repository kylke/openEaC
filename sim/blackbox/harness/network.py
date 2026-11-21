# SPDX-License-Identifier: Apache-2.0
"""Networks: plain Starlark values (adr/0008, adr/0009), a Network Description or
a Network Extension of it, read with starlark-rust (starlark-pyo3), the engine of
the Config Generator. Every object is complete (fields left unset hold their
default), so nothing here applies defaults."""
import os

import starlark


def _eval(path):
    path = os.path.normpath(path)
    with open(path) as f:
        ast = starlark.parse(path, f.read(), starlark.Dialect.extended())
    module = starlark.Module()
    # load() paths are relative to the loading file, as in the Config Generator.
    loader = starlark.FileLoader(lambda p: _eval(os.path.join(os.path.dirname(path), p)).freeze())
    starlark.eval(module, ast, starlark.Globals.standard(), loader)
    return module


LANGUAGES = [1]


class Network:
    """A network(...) or extend(...) value: buses, ECU names, frames (each with
    its PDU and the PDU's signals), and who contributed."""

    def __init__(self, value):
        if value["language"] not in LANGUAGES:
            raise ValueError(f"network language {value['language']} is not supported (known: {LANGUAGES})")
        self.value = value
        self.contributors = list(value["contributors"])
        self.buses = {b["name"]: b for b in value["buses"]}
        self.ecus = [e["name"] for e in value["ecus"]]
        self.frames = {f["name"]: f for f in value["frames"]}
        self.signals = {}
        self.frame_of = {}
        for f in value["frames"]:
            for s in f["pdu"]["signals"]:
                self.signals[s["name"]] = s
                self.frame_of[s["name"]] = f

    def frame_by_id(self, bus, can_id):
        for f in self.frames.values():
            if f["bus"] == bus and f["id"] == can_id:
                return f
        return None

    def sent_by(self, ecu):
        return [f for f in self.frames.values() if f["sender"] == ecu]


def load_network(path, name):
    """Evaluates the Network Description at path and returns its value `name`.
    Errors are starlark.StarlarkError, with the file and line of the faulty call."""
    return Network(_eval(path)[name])
