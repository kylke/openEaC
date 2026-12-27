// SPDX-License-Identifier: Apache-2.0
//! The SIL Kit Adapter (adr/0014): joins one ECU Application to SIL Kit's CAN
//! buses, and runs it one Step at a time on SIL Kit's clock.
//!
//! All that happens comes as an `Event` in one queue, from SIL Kit's thread
//! (silkit.rs) and from the one that reads the ECU's pipe (ecu.rs). The loop
//! here is the only one that reads it.

mod api;
mod ecu;
mod options;
mod silkit;
mod step;

use std::collections::BTreeSet;
use std::io::Write;
use std::process::ExitCode;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError};
use std::time::{Duration, Instant};

use ecu::{Ecu, Manifest};
use options::Options;
use silkit::SilKit;
use step::{Frame, Record};

/// How often to look for a Ctrl-C, and whether the ECU's command still runs.
const LOOK: Duration = Duration::from_millis(20);
/// How long to wait for the start before a note says what it needs.
const PATIENCE: Duration = Duration::from_secs(1);
/// How long the others may take to end before the adapter leaves all the same.
const SHUT_DOWN: Duration = Duration::from_secs(2);
/// SIL Kit's own programs.
const REGISTRY: &str = "SilKitRegistry";
const CONTROLLER: &str = "SystemController";

/// A Frame that another program sent.
pub struct Received {
    time_ns: u64,
    /// Its bus, by its place in the manifest.
    bus: usize,
    frame: Frame,
}

pub enum Event {
    /// SIL Kit grants a step. All that was sent before it has come before it.
    Step {
        now_ns: u64,
        duration_ns: u64,
    },
    Frame(Received),
    /// Another program sent a Frame the step protocol cannot carry.
    NotClassic(u32),
    Joined(String),
    Left(String),
    /// Another program was lost, or reported an error. The run may go on.
    Lost(String),
    /// The run cannot go on; `None`: because of the program lost last.
    Broken(Option<String>),
    /// The run ends in order: another program stopped it.
    Stopping,
    /// The run has ended, and the others know.
    ShutDown,
    /// The ECU says something.
    Ecu(Record),
    /// The ECU closed its pipe, or it cannot be read.
    EcuClosed(Option<String>),
}

/// How a run ends.
enum End {
    /// In order: Ctrl-C, or another program stopped it.
    Stopped,
    Failed(String),
}

impl From<String> for End {
    fn from(why: String) -> End {
        End::Failed(why)
    }
}

struct Adapter {
    options: Options,
    manifest: Manifest,
    ecu: Ecu,
    silkit: SilKit,
    events: Receiver<Event>,
    /// For the ECU, once their time has come.
    frames: Vec<Received>,
    /// The programs on SIL Kit, without its registry.
    tools: BTreeSet<String>,
    lost: Option<String>,
    stopping: bool,
    /// A step is granted and not completed.
    in_step: bool,
    started: bool,
    dropped: bool,
    /// The ECU's clock less SIL Kit's: not 0 once it has started again.
    ahead_ns: i64,
}

impl Adapter {
    fn new(options: Options, manifest: Manifest) -> Result<Adapter, String> {
        let (sender, events) = channel();
        let name = options.name.as_deref().unwrap_or(&manifest.ecu);
        let buses = options.names_of(&manifest.buses)?;
        let library = options.library.as_deref();
        // Before SIL Kit: a command started later would hold its connections, and
        // so keep them open when the adapter is killed.
        let ecu = Ecu::start(&manifest, sender.clone())?;
        let silkit = SilKit::join(library, &options.registry, name, &buses, options.step_ns, &sender)?;
        note(&format!("SIL Kit {}: joined {} as {name}, on {}", silkit.version(), options.registry, buses.join(", ")));
        Ok(Adapter {
            options,
            manifest,
            ecu,
            silkit,
            events,
            frames: Vec::new(),
            tools: BTreeSet::new(),
            lost: None,
            stopping: false,
            in_step: false,
            started: false,
            dropped: false,
            ahead_ns: 0,
        })
    }

    /// Until the run ends.
    fn run(&mut self) -> End {
        let end = match self.steps() {
            Err(end) => end,
            Ok(never) => match never {},
        };
        // A Ctrl-C also reaches the ECU, which may end first.
        let end = if interrupted() { End::Stopped } else { end };
        self.leave(&end);
        end
    }

    fn steps(&mut self) -> Result<std::convert::Infallible, End> {
        self.wait_hello()?;
        self.silkit.start()?;
        loop {
            let (now_ns, duration_ns) = self.wait_step()?;
            self.step(now_ns, now_ns + duration_ns)?;
            self.in_step = false;
            self.silkit.complete_step()?;
        }
    }

    /// Waits a moment for an event, and takes care of it; gives back a `Step` or
    /// what the ECU says.
    fn next(&mut self) -> Result<Option<Event>, End> {
        if interrupted() {
            return Err(End::Stopped);
        }
        let event = match self.events.recv_timeout(LOOK) {
            Ok(event) => event,
            Err(RecvTimeoutError::Timeout) => match self.ecu.ended() {
                Some(end) => return Err(End::Failed(end)),
                None => return Ok(None),
            },
            Err(RecvTimeoutError::Disconnected) => unreachable!("SIL Kit's handlers hold a sender"),
        };
        match event {
            Event::Step { .. } => {
                self.in_step = true;
                return Ok(Some(event));
            }
            Event::Frame(frame) => self.frames.push(frame),
            Event::NotClassic(id) => {
                if !std::mem::replace(&mut self.dropped, true) {
                    note(&format!(
                        "dropped the Frame {id:x}, as all that are not classic CAN data frames with a valid id"
                    ));
                }
            }
            Event::Joined(name) => {
                if name != REGISTRY {
                    note(&format!("{name} joined SIL Kit"));
                    self.tools.insert(name);
                }
            }
            Event::Left(name) => {
                note(&format!("{name} left SIL Kit"));
                self.tools.remove(&name);
            }
            Event::Lost(why) => self.lost = Some(why),
            Event::Broken(why) => {
                let why = why.or(self.lost.take()).unwrap_or("a program was lost or reported an error".into());
                return Err(End::Failed(format!("the run cannot go on: {why}")));
            }
            Event::Stopping | Event::ShutDown => self.stopping = true,
            Event::EcuClosed(why) => return Err(End::Failed(why.unwrap_or_else(|| self.ecu.why_closed()))),
            Event::Ecu(Record::Hello { version, .. }) if version != step::VERSION => {
                return Err(End::Failed(format!(
                    "the ECU speaks version {version} of the step protocol, the adapter {}",
                    step::VERSION
                )));
            }
            Event::Ecu(_) => return Ok(Some(event)),
        }
        Ok(None)
    }

    /// Waits until the ECU stands still at the time 0 of its clock.
    fn wait_hello(&mut self) -> Result<(), End> {
        loop {
            let Some(Event::Ecu(Record::Hello { controllers, .. })) = self.next()? else { continue };
            for (bus, id) in &self.manifest.buses {
                if controllers & (1 << id) == 0 {
                    return Err(End::Failed(format!("bus {bus}: the ECU has no CAN controller {id}")));
                }
            }
            return Ok(());
        }
    }

    fn wait_step(&mut self) -> Result<(u64, u64), End> {
        let (since, mut told) = (Instant::now(), self.started);
        loop {
            if self.stopping {
                return Err(End::Stopped);
            }
            if let Some(Event::Step { now_ns, duration_ns }) = self.next()? {
                self.started = true;
                return Ok((now_ns, duration_ns));
            }
            if !told && since.elapsed() > PATIENCE {
                told = true;
                self.say_what_the_start_waits_for();
            }
        }
    }

    fn say_what_the_start_waits_for(&self) {
        if self.tools.contains(CONTROLLER) {
            return note("waiting for the programs that SIL Kit's system controller names: all start together");
        }
        let own = self.options.name.as_deref().unwrap_or(&self.manifest.ecu);
        let mut names: Vec<&str> = self.tools.iter().map(String::as_str).filter(|name| *name != own).collect();
        if names.is_empty() {
            names.push("<tool>");
        }
        note(&format!(
            "waiting for SIL Kit's system controller, which starts all together. Give it all their names: \
             sil-kit-system-controller --connect-uri {} {own} {}",
            self.options.registry,
            names.join(" ")
        ));
    }

    /// Gives the ECU the Frames sent before `now_ns`, and runs it to `until_ns`.
    fn step(&mut self, now_ns: u64, until_ns: u64) -> Result<(), End> {
        // One sent at `now_ns` may have come already, or not: it waits.
        let (mut due, later) =
            std::mem::take(&mut self.frames).into_iter().partition::<Vec<_>, _>(|f| f.time_ns < now_ns);
        self.frames = later;
        // Several programs' Frames come in any order; one program's keep theirs.
        due.sort_by_key(|f| (f.time_ns, f.bus, f.frame.extended, f.frame.id));
        let mut records: Vec<_> = due.iter().map(|f| step::frame(self.manifest.buses[f.bus].1, &f.frame)).collect();
        records.push(step::run(until_ns.saturating_add_signed(self.ahead_ns)));
        self.ecu.write(&records)?;
        loop {
            match self.next()? {
                Some(Event::Ecu(Record::Done)) => return Ok(()),
                Some(Event::Ecu(Record::Frame { controller, frame })) => {
                    if let Some(bus) = self.manifest.buses.iter().position(|(_, id)| *id == controller) {
                        self.silkit.send(bus, &frame)?;
                    }
                }
                Some(Event::Ecu(Record::Hello { time_ns, token: 0, .. })) => {
                    note(&format!("the ECU started again, before {:.6} s", until_ns as f64 / 1e9));
                    self.ahead_ns = time_ns as i64 - until_ns as i64;
                    return Ok(());
                }
                _ => {}
            }
        }
    }

    /// Ends the run for all that take part, if it runs.
    fn leave(&mut self, end: &End) {
        if !self.started {
            return;
        }
        if std::mem::take(&mut self.in_step) {
            let _ = self.silkit.complete_step();
        }
        let reason = match end {
            End::Stopped => c"stopped",
            End::Failed(_) => c"the ECU, or its adapter, failed",
        };
        if !self.stopping && self.silkit.stop(reason).is_err() {
            return; // it cannot stop any more
        }
        let deadline = Instant::now() + SHUT_DOWN;
        while let Ok(event) = self.events.recv_timeout(deadline.saturating_duration_since(Instant::now())) {
            match event {
                Event::ShutDown => return,
                Event::Step { .. } => drop(self.silkit.complete_step()),
                _ => {}
            }
        }
    }
}

fn note(text: &str) {
    // Not eprintln!, which panics when nobody reads the notes any more.
    let _ = writeln!(std::io::stderr(), "silkit-adapter: {text}");
}

static INTERRUPTED: AtomicBool = AtomicBool::new(false);

/// Whether the user, or another program, told the adapter to end.
pub fn interrupted() -> bool {
    INTERRUPTED.load(Ordering::Relaxed)
}

extern "C" fn on_signal(_signal: i32) {
    INTERRUPTED.store(true, Ordering::Relaxed);
}

fn catch_signals() {
    extern "C" {
        fn signal(number: i32, handler: extern "C" fn(i32)) -> usize;
    }
    for number in [1, 2, 15] {
        // SIGHUP, SIGINT, SIGTERM. SAFETY: the handler only stores a flag.
        unsafe { signal(number, on_signal) };
    }
}

fn main() -> ExitCode {
    let options = match Options::parse(std::env::args().skip(1)) {
        Ok(Some(options)) => options,
        Ok(None) => {
            print!("{}", options::HELP);
            return ExitCode::SUCCESS;
        }
        Err(why) => {
            note(&format!("{why} (see --help)"));
            return ExitCode::from(2);
        }
    };
    catch_signals();
    let adapter = Manifest::load(&options.manifest).and_then(|manifest| Adapter::new(options, manifest));
    let end = match adapter {
        Ok(mut adapter) => adapter.run(),
        Err(_) if interrupted() => End::Stopped,
        Err(why) => End::Failed(why),
    };
    match end {
        End::Stopped => ExitCode::SUCCESS,
        End::Failed(why) => {
            note(&why);
            ExitCode::FAILURE
        }
    }
}
