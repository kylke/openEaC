# SPDX-License-Identifier: Apache-2.0
"""Bus Channels: the record stream between an emulated CAN controller and the
host, protocol version 1 (spec/bus-channel.md). COBS-framed records, each
followed by 0x00; a hello first, then frames."""
import queue
import socket
import struct
import threading
import time
from dataclasses import dataclass

PROTOCOL_VERSION = 1
RECORD_HELLO = 0x00
RECORD_FRAME = 0x01
FLAG_EXTENDED = 0x01
FLAG_REMOTE = 0x02
_FRAME_HEADER = struct.Struct("<BIBBI")  # type, can_id, flags, length, time_us
MAX_LENGTH = 8  # classic CAN


def cobs_encode(data):
    out = bytearray([0])
    code_pos, code = 0, 1
    for byte in data:
        if byte == 0:
            out[code_pos] = code
            code_pos, code = len(out), 1
            out.append(0)
        else:
            out.append(byte)
            code += 1
            if code == 0xFF:
                out[code_pos] = code
                code_pos, code = len(out), 1
                out.append(0)
    out[code_pos] = code
    return bytes(out) + b"\0"


def cobs_decode(data):
    out = bytearray()
    i = 0
    while i < len(data):
        code = data[i]
        if code == 0 or i + code > len(data) + 1:
            raise ValueError("malformed COBS record")
        out += data[i + 1 : i + code]
        i += code
        if code != 0xFF and i < len(data):
            out.append(0)
    return bytes(out)


@dataclass
class Frame:
    can_id: int
    data: bytes
    time_us: int = 0  # ECU time of a frame the ECU sent
    extended: bool = False
    host_time: float = 0.0  # time.monotonic() when the host read it


def frame_record(can_id, data, extended=False, time_us=0):
    """The frame record (before COBS) of a frame."""
    flags = FLAG_EXTENDED if extended else 0
    return _FRAME_HEADER.pack(RECORD_FRAME, can_id, flags, len(data), time_us) + bytes(data)


def parse_record(record, host_time=0.0):
    """A decoded record: ("hello", protocol_version, controller_id), a Frame, or
    None for a record a receiver drops (spec/bus-channel.md, Receiving)."""
    if len(record) == 3 and record[0] == RECORD_HELLO:
        return ("hello", record[1], record[2])
    if len(record) >= _FRAME_HEADER.size and record[0] == RECORD_FRAME:
        _, can_id, flags, length, time_us = _FRAME_HEADER.unpack_from(record)
        if length <= MAX_LENGTH and len(record) == _FRAME_HEADER.size + length and not flags & FLAG_REMOTE:
            data = bytes(record[_FRAME_HEADER.size :])
            return Frame(can_id, data, time_us, bool(flags & FLAG_EXTENDED), host_time)
    return None


class BusChannel:
    """One Bus Channel, connected to the Unix socket the emulator serves."""

    def __init__(self, path, connect_timeout=5.0):
        deadline = time.monotonic() + connect_timeout
        while True:
            try:
                self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.sock.connect(path)
                break
            except OSError:
                self.sock.close()
                if time.monotonic() > deadline:
                    raise
                time.sleep(0.02)
        self.path = path
        self.hello = None
        self._records = queue.Queue()
        self._send_lock = threading.Lock()
        self._listeners = []
        self._thread = threading.Thread(target=self._read, daemon=True)
        self._thread.start()

    def _read(self):
        buffer = b""
        while True:
            try:
                chunk = self.sock.recv(4096)
            except OSError:
                break
            if not chunk:
                break
            buffer += chunk
            while b"\0" in buffer:
                raw, buffer = buffer.split(b"\0", 1)
                if raw:
                    self._record(raw, time.monotonic())
        self._records.put(None)

    def _record(self, raw, host_time):
        try:
            record = parse_record(cobs_decode(raw), host_time)
        except ValueError:
            record = None
        if isinstance(record, Frame):
            for listener in list(self._listeners):
                listener(record)
            self._records.put(("frame", record))
        elif record is not None:
            self._records.put(record)

    def expect_hello(self, timeout=5.0):
        """Waits for the ECU's hello; refuses an unknown protocol version.
        Returns the controller id."""
        record = self._records.get(timeout=timeout)
        if record is None or record[0] != "hello":
            raise AssertionError(f"{self.path}: expected a hello record first, got {record!r}")
        _, version, controller = record
        if version != PROTOCOL_VERSION:
            raise AssertionError(f"{self.path}: Bus Channel protocol version {version}, this harness knows {PROTOCOL_VERSION}")
        self.hello = (version, controller)
        return controller

    def receive(self, timeout=1.0):
        """Next frame the ECU sent, or None when none comes within timeout."""
        deadline = time.monotonic() + timeout
        while True:
            try:
                record = self._records.get(timeout=max(0.0, deadline - time.monotonic()))
            except queue.Empty:
                return None
            if record is None:
                return None
            if record[0] == "frame":
                return record[1]

    def listen(self, callback):
        """Calls callback(frame) from the reader thread for every frame the ECU sends."""
        self._listeners.append(callback)

    def send(self, can_id, data, extended=False):
        with self._send_lock:
            self.sock.sendall(cobs_encode(frame_record(can_id, data, extended)))

    def close(self):
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        self.sock.close()
