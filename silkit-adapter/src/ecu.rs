// SPDX-License-Identifier: Apache-2.0
//! The ECU: its ECU Manifest (netsim's format `netsim-ecu/2`, of which the
//! adapter reads what it needs), its command and its two pipes. Its console is
//! the adapter's stdout.

use std::fs::{File, OpenOptions};
use std::io::{ErrorKind, Read, Write};
use std::os::unix::fs::{FileTypeExt, OpenOptionsExt};
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::mpsc::Sender;
use std::time::{Duration, Instant};

use serde_json::Value;

use crate::{interrupted, step, Event};

const FORMAT: &str = "netsim-ecu/2";
/// The most bytes of a write that the host never cuts (`PIPE_BUF`).
const WRITE_MAX: usize = 4096;
/// Linux's values, the same on x86_64 and aarch64.
const O_NONBLOCK: i32 = 0o4000;
const SIGTERM: i32 = 15;
/// From SIGTERM to SIGKILL.
const STOP_GRACE: Duration = Duration::from_secs(10);
/// Until SIGTERM is sent again: a container that is still starting loses it.
/// Then twice as long each time: a shell that cleans up begins again with each.
const TERM_AGAIN: Duration = Duration::from_millis(500);
/// How long an ECU that closed its pipes has to say its exit status.
const EXIT_GRACE: Duration = Duration::from_secs(2);
const RETRY: Duration = Duration::from_millis(5);

extern "C" {
    fn kill(pid: i32, signal: i32) -> i32;
}

pub struct Manifest {
    folder: PathBuf,
    pub ecu: String,
    command: Vec<String>,
    /// Its buses, each with the id of the controller on it.
    pub buses: Vec<(String, u8)>,
    input: PathBuf,
    output: PathBuf,
}

impl Manifest {
    pub fn load(path: &Path) -> Result<Manifest, String> {
        let fail = |text: &str| format!("{}: {text}", path.display());
        let text = std::fs::read(path).map_err(|e| fail(&e.to_string()))?;
        let data: Value = serde_json::from_slice(&text).map_err(|e| fail(&format!("not JSON: {e}")))?;
        if data["format"] != FORMAT {
            return Err(fail(&format!("not an ECU Manifest of the format {FORMAT}")));
        }
        let string = |value: &Value, name: &str| match value.as_str() {
            Some(s) if !s.is_empty() => Ok(s.to_string()),
            _ => Err(fail(&format!("{name} must be a non-empty string"))),
        };
        let list = |name: &str| match data[name].as_array() {
            Some(list) if !list.is_empty() => Ok(list),
            _ => Err(fail(&format!("{name} must be a non-empty list"))),
        };
        let folder = std::path::absolute(path).map_err(|e| fail(&e.to_string()))?;
        let folder = folder.parent().expect("a file is in a folder").to_path_buf();

        let mut command = list("command")?.iter().map(|w| string(w, "command")).collect::<Result<Vec<_>, _>>()?;
        if command[0].contains('/') {
            command[0] = folder.join(&command[0]).display().to_string(); // else found on PATH
        }
        let mut buses: Vec<(String, u8)> = Vec::new();
        for channel in list("channels")? {
            let bus = string(&channel["bus"], "a channel's bus")?;
            if channel["kind"] != "can" {
                return Err(fail(&format!("bus {bus}: its kind must be can")));
            }
            let controller = match channel["controller"].as_u64() {
                Some(id) if id < 32 => id as u8,
                _ => return Err(fail(&format!("bus {bus}: its controller must be a number from 0 to 31"))),
            };
            if buses.iter().any(|(b, c)| *b == bus || *c == controller) {
                return Err(fail(&format!("bus {bus}: the bus, or its controller, is there twice")));
            }
            buses.push((bus, controller));
        }
        Ok(Manifest {
            ecu: string(&data["ecu"], "ecu")?,
            command,
            buses,
            input: folder.join(string(&data["step"]["in"], "step.in")?),
            output: folder.join(string(&data["step"]["out"], "step.out")?),
            folder,
        })
    }
}

/// The running ECU; stopped when dropped.
pub struct Ecu {
    child: Child,
    input: PathBuf,
    /// Open once the ECU has said hello.
    pipe: Option<File>,
}

impl Ecu {
    /// Runs its command. What it says comes as events.
    pub fn start(manifest: &Manifest, events: Sender<Event>) -> Result<Ecu, String> {
        let child = Command::new(&manifest.command[0])
            .args(&manifest.command[1..])
            .current_dir(&manifest.folder)
            .stdin(Stdio::null())
            .spawn()
            .map_err(|e| format!("cannot start {}: {e}", manifest.command[0]))?;
        let output = manifest.output.clone();
        std::thread::spawn(move || {
            let end = listen(&output, &events).err();
            let _ = events.send(Event::EcuClosed(end));
        });
        Ok(Ecu { child, input: manifest.input.clone(), pipe: None })
    }

    /// Writes whole records.
    pub fn write(&mut self, records: &[Vec<u8>]) -> Result<(), String> {
        let mut wire = Vec::with_capacity(WRITE_MAX);
        for (i, record) in records.iter().enumerate() {
            wire.extend(record);
            if records.get(i + 1).is_none_or(|next| wire.len() + next.len() > WRITE_MAX) {
                self.write_once(&wire)?;
                wire.clear();
            }
        }
        Ok(())
    }

    /// At most `WRITE_MAX` bytes: the pipe takes all of them, or none.
    fn write_once(&mut self, wire: &[u8]) -> Result<(), String> {
        if self.pipe.is_none() {
            let opened = OpenOptions::new().write(true).custom_flags(O_NONBLOCK).open(&self.input);
            self.pipe = Some(opened.map_err(|e| format!("{}: {e}", self.input.display()))?);
        }
        let pipe = self.pipe.as_mut().expect("opened above");
        loop {
            match pipe.write(wire) {
                Ok(_) => return Ok(()),
                Err(e)
                    if e.kind() == ErrorKind::WouldBlock
                        && !interrupted()
                        && self.child.try_wait().is_ok_and(|s| s.is_none()) =>
                {
                    std::thread::sleep(Duration::from_micros(100));
                }
                Err(e) => return Err(format!("the ECU does not read its pipe: {e}")),
            }
        }
    }

    /// How its command ended, if it has.
    pub fn ended(&mut self) -> Option<String> {
        self.child.try_wait().ok().flatten().map(|status| format!("the ECU ended, with {}", said(status)))
    }

    /// Why it closed its pipes.
    pub fn why_closed(&mut self) -> String {
        let deadline = Instant::now() + EXIT_GRACE;
        while Instant::now() < deadline {
            if let Some(end) = self.ended() {
                return end;
            }
            std::thread::sleep(RETRY);
        }
        "the ECU closed its pipes".into()
    }

    /// SIGTERM, a few times if it goes on, then SIGKILL after 10 s.
    pub fn stop(&mut self) {
        let begin = Instant::now();
        let (deadline, mut term) = (begin + STOP_GRACE, begin);
        while self.ended().is_none() {
            if Instant::now() > deadline {
                let _ = self.child.kill();
                let _ = self.child.wait();
                return;
            }
            if Instant::now() >= term {
                // SAFETY: kill(2) takes plain integers. The child is not reaped yet, so the id is its own.
                unsafe { kill(self.child.id() as i32, SIGTERM) };
                term += TERM_AGAIN.max(term - begin);
            }
            // An emulator that stands still at its pipe sees the signal only
            // when something comes.
            let _ = OpenOptions::new()
                .write(true)
                .custom_flags(O_NONBLOCK)
                .open(&self.input)
                .and_then(|mut pipe| pipe.write(&step::hello_request(1)));
            std::thread::sleep(RETRY);
        }
    }
}

impl Drop for Ecu {
    fn drop(&mut self) {
        self.stop();
    }
}

fn said(status: ExitStatus) -> String {
    match (status.code(), status.signal()) {
        (Some(code), _) => format!("status {code}"),
        (None, signal) => format!("signal {}", signal.unwrap_or(0)),
    }
}

/// Tells what the ECU says, until it closes its pipe.
fn listen(path: &Path, events: &Sender<Event>) -> Result<(), String> {
    let fail = |text: &str| format!("{}: {text}", path.display());
    // Opening waits for an ECU at the other end; its command may still have to make the pipe.
    let mut pipe = loop {
        match File::open(path) {
            Ok(pipe) => break pipe,
            Err(e) if e.kind() == ErrorKind::NotFound => std::thread::sleep(RETRY),
            Err(e) => return Err(fail(&e.to_string())),
        }
    };
    if !pipe.metadata().is_ok_and(|m| m.file_type().is_fifo()) {
        return Err(fail("not a pipe"));
    }
    // The lock netsim takes too: two would take each other's records.
    pipe.try_lock().map_err(|_| fail("another program drives this ECU"))?;
    let (mut chunk, mut run) = ([0; 4096], Vec::new());
    loop {
        let n = match pipe.read(&mut chunk) {
            Ok(0) => return Ok(()),
            Ok(n) => n,
            Err(e) if e.kind() == ErrorKind::Interrupted => continue,
            Err(e) => return Err(fail(&e.to_string())),
        };
        for part in chunk[..n].split_inclusive(|&b| b == 0) {
            run.extend(part);
            if run.last() == Some(&0) {
                run.pop();
                if let Some(record) = step::parse(&run) {
                    let _ = events.send(Event::Ecu(record));
                }
                run.clear();
            }
        }
    }
}
