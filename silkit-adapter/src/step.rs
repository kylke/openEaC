// SPDX-License-Identifier: Apache-2.0
//! The records of the step protocol, version 1 (`spec/step-protocol.md`).

pub const VERSION: u8 = 1;
/// The most data bytes of a Frame.
pub const MAX_LENGTH: usize = 8;
/// The most bytes between two zeros that can hold a record.
const RUN_MAX: usize = 22;
/// The type, id, flags, length and time of a frame record, before its data.
const FRAME_HEADER: usize = 11;

const HELLO: u8 = 0x00;
const FRAME: u8 = 0x01;
const HELLO_REQUEST: u8 = 0x02;
const RUN: u8 = 0x03;
const DONE: u8 = 0x04;
const FLAG_EXTENDED: u8 = 0x01;
const FLAG_REMOTE: u8 = 0x02;

/// A classic CAN data frame.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub id: u32,
    pub extended: bool,
    pub data: Vec<u8>,
}

/// What an ECU says. Times are its own, from its CAN driver's start.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Record {
    /// `controllers`: bit N is set when it has the CAN controller with id N.
    /// `token`: a hello request's, or 0 when its CAN driver initializes.
    Hello {
        version: u8,
        controllers: u32,
        time_ns: u64,
        token: u32,
    },
    Frame {
        controller: u8,
        frame: Frame,
    },
    Done,
}

/// The record in `run`, the bytes between two zeros; `None` for what must be dropped.
pub fn parse(run: &[u8]) -> Option<Record> {
    let record = decode(run)?;
    let u32_at = |i: usize| u32::from_le_bytes(record[i..i + 4].try_into().expect("4 bytes"));
    match (record.first()?, record.len()) {
        (&HELLO, 18) => Some(Record::Hello {
            version: record[1],
            controllers: u32_at(2),
            time_ns: u64::from_le_bytes(record[6..14].try_into().expect("8 bytes")),
            token: u32_at(14),
        }),
        (&FRAME, length) if length >= 2 + FRAME_HEADER => {
            let (frame, data) = (&record[2..], &record[2 + FRAME_HEADER..]);
            let fits = data.len() <= MAX_LENGTH && data.len() == frame[6] as usize;
            if frame[0] != FRAME || !fits || frame[5] & FLAG_REMOTE != 0 {
                return None;
            }
            let frame = Frame { id: u32_at(3), extended: frame[5] & FLAG_EXTENDED != 0, data: data.to_vec() };
            Some(Record::Frame { controller: record[1], frame })
        }
        (&DONE, 9) => Some(Record::Done),
        _ => None,
    }
}

/// A Frame for the ECU's controller, as it goes on the pipe.
pub fn frame(controller: u8, frame: &Frame) -> Vec<u8> {
    let mut record = vec![FRAME, controller, FRAME];
    record.extend(frame.id.to_le_bytes());
    record.push(if frame.extended { FLAG_EXTENDED } else { 0 });
    record.push(frame.data.len() as u8);
    record.extend([0; 4]); // no time
    record.extend(&frame.data);
    encode(&record)
}

/// A `run` until that time of the ECU, as it goes on the pipe.
pub fn run(until_ns: u64) -> Vec<u8> {
    let mut record = vec![RUN];
    record.extend(until_ns.to_le_bytes());
    encode(&record)
}

/// A hello request, as it goes on the pipe.
pub fn hello_request(token: u32) -> Vec<u8> {
    let mut record = vec![HELLO_REQUEST];
    record.extend(token.to_le_bytes());
    encode(&record)
}

/// COBS and the zero that ends it. A record is too short for COBS's code 0xFF.
fn encode(record: &[u8]) -> Vec<u8> {
    let mut wire = Vec::with_capacity(record.len() + 2);
    for group in record.split(|&b| b == 0) {
        wire.push(group.len() as u8 + 1);
        wire.extend(group);
    }
    wire.push(0);
    wire
}

fn decode(run: &[u8]) -> Option<Vec<u8>> {
    if run.len() > RUN_MAX {
        return None;
    }
    let (mut record, mut rest) = (Vec::with_capacity(run.len()), run);
    while let Some((&code, after)) = rest.split_first() {
        let group = after.get(..(code as usize).checked_sub(1)?)?;
        record.extend(group);
        rest = &after[group.len()..];
        if !rest.is_empty() {
            record.push(0);
        }
    }
    Some(record)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    fn bytes(cell: &str) -> Vec<u8> {
        cell.trim_matches('`').split(' ').map(|b| u8::from_str_radix(b, 16).unwrap()).collect()
    }

    /// The tables of the spec's section 8.
    #[test]
    fn the_specs_test_vectors() {
        let spec = std::fs::read_to_string(concat!(env!("CARGO_MANIFEST_DIR"), "/../spec/step-protocol.md")).unwrap();
        let section = spec.split("## 8. Test vectors").nth(1).unwrap();
        let (mut valid, mut dropped) = (0, 0);
        for line in section.lines().filter(|l| l.starts_with("| ") && l.ends_with("` |")) {
            let cells: Vec<&str> = line.trim_matches('|').split(" | ").map(str::trim).collect();
            let wire = bytes(cells.last().unwrap());
            let run = &wire[..wire.len() - 1];
            if cells.len() == 3 {
                assert_eq!(parse(run), None, "{line}");
                dropped += 1;
                continue;
            }
            valid += 1;
            let fields: HashMap<&str, &str> =
                cells[1].trim_matches('`').split(' ').filter_map(|f| f.split_once('=')).collect();
            let number = |key: &str| match fields[key].strip_prefix("0x") {
                Some(hex) => u64::from_str_radix(hex, 16).unwrap(),
                None => fields[key].parse().unwrap(),
            };
            let ours = match fields["type"] {
                "hello" => Record::Hello {
                    version: number("version") as u8,
                    controllers: number("controllers") as u32,
                    time_ns: number("time_ns"),
                    token: number("token") as u32,
                },
                "done" => Record::Done,
                "run" => {
                    assert_eq!(super::run(number("until_ns")), wire, "{line}");
                    continue;
                }
                "hello_request" => {
                    assert_eq!(hello_request(number("token") as u32), wire, "{line}");
                    continue;
                }
                _ => {
                    let data = fields["data"];
                    let data = (0..data.len() / 2).map(|i| u8::from_str_radix(&data[2 * i..2 * i + 2], 16).unwrap());
                    let sent =
                        Frame { id: number("can_id") as u32, extended: number("extended") == 1, data: data.collect() };
                    let controller = number("controller") as u8;
                    if number("time_us") == 0 {
                        assert_eq!(super::frame(controller, &sent), wire, "{line}");
                    }
                    Record::Frame { controller, frame: sent }
                }
            };
            assert_eq!(parse(run), Some(ours), "{line}");
        }
        assert!(valid >= 10 && dropped >= 11, "{valid} and {dropped}");
    }
}
