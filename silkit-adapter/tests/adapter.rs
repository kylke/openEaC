// SPDX-License-Identifier: Apache-2.0
//! The adapter as its user runs it, on the real SIL Kit: next to its registry,
//! its system controller and another program (tool.c). They need SIL Kit
//! unpacked at SILKIT_DIR, a C compiler and Python; without SILKIT_DIR they pass with
//! a note, unless SILKIT_ADAPTER_REQUIRE_ALL is set. The ECU is a script
//! (ecu.py), and in two tests openEaC's Door, when it is built.

use std::io::Read;
use std::net::TcpListener;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

const ADAPTER: &str = env!("CARGO_BIN_EXE_silkit-adapter");
const HERE: &str = env!("CARGO_MANIFEST_DIR");

fn missing(what: &str) {
    assert!(std::env::var_os("SILKIT_ADAPTER_REQUIRE_ALL").is_none(), "{what}");
    eprintln!("skipped: {what}");
}

fn silkit() -> Option<PathBuf> {
    let dir = std::env::var_os("SILKIT_DIR").map(PathBuf::from);
    if dir.is_none() {
        missing("SIL Kit's folder is not given (set SILKIT_DIR)");
    }
    dir
}

/// The manifest of openEaC's Door, when it is built. There is one Door, with one
/// pair of pipes: the tests take turns, each while it holds the guard.
fn door() -> Option<(PathBuf, MutexGuard<'static, ()>)> {
    static TURN: Mutex<()> = Mutex::new(());
    let testbed = Path::new(HERE).join("../testbed");
    let built = [("build/mps2-an386", "door.ecu.json"), ("build/host-mps2-an386", "door.host.ecu.json")];
    let found = built.iter().find(|(build, _)| testbed.join(build).join("apps/door/door.elf").exists());
    if found.is_none() {
        missing("openEaC's Door is not built");
    }
    let (_, manifest) = found?;
    let turn = TURN.lock().unwrap_or_else(|failed| failed.into_inner());
    Some((testbed.join("apps/door").join(manifest), turn))
}

fn until(what: &str, mut condition: impl FnMut() -> bool) {
    let deadline = Instant::now() + Duration::from_secs(20);
    while !condition() {
        assert!(Instant::now() < deadline, "timed out: {what}");
        std::thread::sleep(Duration::from_millis(5));
    }
}

/// A folder of the test, removed at its end.
struct Folder(PathBuf);

impl Folder {
    fn new(name: &str) -> Folder {
        let path = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("{name}-{}", std::process::id()));
        std::fs::create_dir_all(&path).unwrap();
        Folder(path)
    }

    /// The manifest of a scripted ECU.
    fn ecu(&self, name: &str, mode: &str) -> PathBuf {
        let path = self.0.join(format!("{name}.ecu.json"));
        let script = format!("{HERE}/tests/ecu.py");
        let mut channels = vec![serde_json::json!({"bus": "Body", "kind": "can", "controller": 0})];
        if mode == "many" {
            channels.push(serde_json::json!({"bus": "Chassis", "kind": "can", "controller": 1}));
        }
        let manifest = serde_json::json!({
            "format": "netsim-ecu/2", "application": name, "ecu": name,
            "command": ["python3", script, name, mode],
            "channels": channels,
            "step": {"in": format!("{name}.in"), "out": format!("{name}.out")},
        });
        std::fs::write(&path, manifest.to_string()).unwrap();
        path
    }
}

impl Drop for Folder {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

/// A program of the test, ended with it. What it prints goes to files, so
/// that nothing has to read it meanwhile.
struct Program {
    child: Child,
    stdout: PathBuf,
}

impl Program {
    fn start(folder: &Folder, name: &str, command: &mut Command) -> Program {
        let stdout = folder.0.join(format!("{name}.stdout"));
        let file = |path: &Path| std::fs::File::create(path).unwrap();
        let errors = file(&stdout.with_extension("stderr"));
        let child = command.stdin(Stdio::null()).stdout(file(&stdout)).stderr(errors).spawn().unwrap();
        Program { child, stdout }
    }

    fn printed(&self) -> String {
        std::fs::read_to_string(&self.stdout).unwrap()
    }

    fn notes(&self) -> String {
        std::fs::read_to_string(self.stdout.with_extension("stderr")).unwrap()
    }

    fn status(&mut self) -> i32 {
        until("a program ends", || self.child.try_wait().unwrap().is_some());
        self.child.wait().unwrap().code().unwrap_or(-1)
    }

    fn signal(&self, name: &str) {
        let id = self.child.id().to_string();
        assert!(Command::new("kill").args(["-s", name, &id]).status().unwrap().success());
    }
}

impl Drop for Program {
    fn drop(&mut self) {
        // SIGINT first, so that an adapter ends its ECU also when a test failed.
        let running = |child: &mut Child| child.try_wait().is_ok_and(|status| status.is_none());
        if running(&mut self.child) {
            let _ = Command::new("kill").args(["-s", "INT", &self.child.id().to_string()]).status();
        }
        let deadline = Instant::now() + Duration::from_secs(3);
        while running(&mut self.child) && Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(5));
        }
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// SIL Kit's registry, and what a test runs with it.
struct Bench {
    silkit: PathBuf,
    folder: Folder,
    uri: String,
    _registry: Program,
}

impl Bench {
    fn new(name: &str) -> Option<Bench> {
        let (silkit, folder) = (silkit()?, Folder::new(name));
        let port = TcpListener::bind("127.0.0.1:0").unwrap().local_addr().unwrap().port();
        let uri = format!("silkit://127.0.0.1:{port}");
        let mut command = Command::new(silkit.join("bin/sil-kit-registry"));
        let registry = Program::start(&folder, "registry", command.args(["--listen-uri", &uri]));
        // its own word: another test may have the port for a moment
        until("the registry listens", || registry.printed().contains("listening on"));
        Some(Bench { silkit, folder, uri, _registry: registry })
    }

    fn controller(&self, names: &[&str]) -> Program {
        let mut command = Command::new(self.silkit.join("bin/sil-kit-system-controller"));
        Program::start(&self.folder, "controller", command.args(["--connect-uri", &self.uri]).args(names))
    }

    /// The bus `Body` is `CAN1` on SIL Kit.
    fn adapter(&self, name: &str, manifest: &Path) -> Program {
        self.adapter_with(name, manifest, &[])
    }

    fn adapter_with(&self, name: &str, manifest: &Path, options: &[&str]) -> Program {
        let mut command = Command::new(ADAPTER);
        command.arg("--manifest").arg(manifest).args(["--registry", &self.uri, "--name", name, "--bus", "Body=CAN1"]);
        command.arg("--library").arg(self.silkit.join("lib/libSilKit.so"));
        Program::start(&self.folder, name, command.args(options))
    }

    fn tool(&self, name: &str, steps: u32, id: &str, period: u32) -> Program {
        static TOOL: OnceLock<PathBuf> = OnceLock::new();
        let tool = TOOL.get_or_init(|| {
            let (out, lib) = (Path::new(env!("CARGO_TARGET_TMPDIR")).join("tool"), self.silkit.join("lib"));
            let mut cc = Command::new("cc");
            cc.arg("-Wall").arg("-I").arg(self.silkit.join("include")).arg(format!("{HERE}/tests/tool.c"));
            cc.arg("-o").arg(&out).arg("-L").arg(&lib).arg("-lSilKit").arg(format!("-Wl,-rpath,{}", lib.display()));
            assert!(cc.status().expect("a C compiler (cc)").success(), "tool.c does not compile");
            out
        });
        let (steps, period) = (steps.to_string(), period.to_string());
        let mut command = Command::new(tool);
        Program::start(&self.folder, name, command.args([&self.uri, name, "CAN1", &steps, id, &period]))
    }
}

/// Two tools and two ECUs: everybody gets each Frame of everybody else, in the
/// Step after the one it was sent in, and an ECU in the same order every time.
#[test]
fn no_frame_is_lost_and_nobody_runs_ahead() {
    const STEPS: usize = 300;
    let mut runs = Vec::new();
    for run in 0..2 {
        let Some(bench) = Bench::new(&format!("frames{run}")) else { return };
        let _controller = bench.controller(&["Door", "Seat", "Bcm", "Gateway"]);
        let mut door = bench.adapter("Door", &bench.folder.ecu("door", "run"));
        let mut seat = bench.adapter("Seat", &bench.folder.ecu("seat", "run"));
        let mut gateway = bench.tool("Gateway", 0, "100", 1);
        let mut bcm = bench.tool("Bcm", STEPS as u32, "200", 1);
        assert_eq!((bcm.status(), gateway.status()), (0, 0));
        assert_eq!((door.status(), seat.status()), (0, 0), "{}", door.notes());

        let printed = bcm.printed();
        assert!(!printed.contains("late") && printed.ends_with("ended\n"), "{printed}");
        // the last step's Frames come only if a step follows
        for (id, count) in [("120", 2), ("100", 1)] {
            for step in 0..STEPS - 1 {
                let data = format!("02{:02x}{:02x}{}", step % 256, step / 256, if id == "120" { "" } else { "00" });
                let line = format!("{step} {id} {data}");
                assert_eq!(printed.lines().filter(|l| *l == line).count(), count, "{line}");
            }
        }
        let console = door.printed();
        let steps: Vec<&str> = console.lines().take(STEPS - 1).collect();
        assert_eq!(steps.len(), STEPS - 1);
        assert_eq!(steps[0], "1");
        for (step, line) in steps.iter().enumerate().skip(1) {
            let sent = step - 1;
            assert_eq!(*line, format!("{} 100:{sent} 120:{sent} 200:{sent}", step + 1), "{console}");
        }
        runs.push(steps.join("\n"));
    }
    assert_eq!(runs[0], runs[1]);
}

/// Two buses, Steps of 5 ms, ids of 11 and 29 bits, and more Frames in a Step
/// than a pipe holds.
#[test]
fn many_frames_on_two_buses() {
    const STEPS: usize = 8;
    let Some(bench) = Bench::new("many") else { return };
    let _controller = bench.controller(&["Door", "Seat"]);
    let adapter = |name: &str, manifest: PathBuf| bench.adapter_with(name, &manifest, &["--step-size", "5"]);
    let mut door = adapter("Door", bench.folder.ecu("door", "many"));
    let mut seat = adapter("Seat", bench.folder.ecu("seat", "many"));
    until("some Steps", || [&door, &seat].iter().all(|ecu| ecu.printed().lines().count() > STEPS));
    door.signal("INT");
    assert_eq!((door.status(), seat.status()), (0, 0), "{}", door.notes());

    let mut frames = String::new();
    for (controller, extended) in [(0, 0), (0, 1), (1, 0), (1, 1)] {
        for i in (0..5000).filter(|i| (i % 2, i / 2 % 2) == (controller, extended)) {
            frames += &format!(" {controller}:123{}:{i}", ["", "x"][extended]);
        }
    }
    for ecu in [&door, &seat] {
        let console = ecu.printed();
        for (step, line) in console.lines().take(STEPS).enumerate() {
            let expected = format!("{}{}", 5 * (step + 1), if step == 0 { "" } else { &frames });
            assert!(line == expected, "Step {step}: {line}");
        }
    }
}

/// openEaC's Door and a Bcm that commands it for 0.5 s, twice.
#[test]
fn the_door_runs_without_netsim() {
    let Some((manifest, _turn)) = door() else { return };
    let mut runs = Vec::new();
    for run in 0..2 {
        let Some(bench) = Bench::new(&format!("door{run}")) else { return };
        let _controller = bench.controller(&["Door", "Bcm"]);
        let mut door = bench.adapter("Door", &manifest);
        let mut bcm = bench.tool("Bcm", 1500, "200", 50);
        assert_eq!((bcm.status(), door.status()), (0, 0), "{}", door.notes());
        let printed = bcm.printed();
        assert!(!printed.contains("late"), "{printed}");
        let status: Vec<u32> = printed
            .lines()
            .filter(|l| l.split(' ').nth(1) == Some("120"))
            .map(|l| l.split(' ').next().unwrap().parse().unwrap())
            .collect();
        assert_eq!(status.len(), 15, "{printed}");
        assert!(status.windows(2).all(|w| w[1] - w[0] == 100), "{status:?}");
        assert!(door.printed().contains("LockRequest 2"), "{}", door.printed());
        runs.push((printed, door.printed()));
    }
    assert_eq!(runs[0], runs[1]);
}

/// A program that is not ours: the CAN reader that comes with SIL Kit, with its
/// own Steps of 5 ms, gets the Door's DoorStatus each 100 ms.
#[test]
fn sil_kits_can_reader_sees_the_door() {
    let Some((manifest, _turn)) = door() else { return };
    let Some(bench) = Bench::new("reader") else { return };
    let _controller = bench.controller(&["Door", "CanReader"]);
    let mut command = Command::new(bench.silkit.join("bin/SilKitDemoCanReader"));
    command.args(["--registry-uri", &bench.uri, "--network", "CAN1", "--hex", "--fast"]);
    let mut reader = Program::start(&bench.folder, "CanReader", &mut command);
    let mut door = bench.adapter("Door", &manifest);
    until("the reader gets 5 Frames", || reader.printed().matches("Receive CAN frame").count() >= 5);
    door.signal("INT");
    assert_eq!((door.status(), reader.status()), (0, 0), "{}", door.notes());

    let (mut step_ms, mut received) = (0, Vec::new());
    let printed = reader.printed();
    for line in printed.lines() {
        if let Some((_, time)) = line.split_once("Simulation step T=") {
            step_ms = time.split_once("ms").unwrap().0.parse::<u32>().unwrap();
        } else if let Some((_, frame)) = line.split_once("Receive CAN frame: ") {
            assert_eq!(frame, "canId=288, data=[02 01 23 15 00 00 00 00]");
            received.push(step_ms);
        }
    }
    assert!(received.windows(2).all(|w| w[1] - w[0] == 100), "{received:?}");
}

#[test]
fn an_ecu_that_crashes_ends_the_run() {
    let Some(bench) = Bench::new("crash") else { return };
    let _controller = bench.controller(&["Door", "Bcm"]);
    let mut door = bench.adapter("Door", &bench.folder.ecu("door", "crash"));
    let mut bcm = bench.tool("Bcm", 0, "200", 1);
    assert_eq!(door.status(), 1);
    assert!(door.notes().ends_with("the ECU ended, with status 3\n"), "{}", door.notes());
    assert_eq!(bcm.status(), 0);
    assert!(bcm.printed().contains("\n98 120 "), "{}", bcm.printed());
}

#[test]
fn an_ecu_that_starts_again_goes_on() {
    let Some(bench) = Bench::new("restart") else { return };
    let _controller = bench.controller(&["Door", "Bcm"]);
    let mut door = bench.adapter("Door", &bench.folder.ecu("door", "restart"));
    let mut bcm = bench.tool("Bcm", 200, "200", 1);
    assert_eq!((bcm.status(), door.status()), (0, 0));
    assert!(door.notes().contains("the ECU started again, before 0.100000 s"), "{}", door.notes());
    let console = door.printed();
    let steps: Vec<&str> = console.lines().collect();
    // its clock began again at 2 us
    assert_eq!(steps[99..102], ["100 200:98", "1.002 200:99", "2.002 200:100"]);
    assert_eq!(steps[149..151], ["50.002 200:148", "1.002 200:149"]);
}

#[test]
fn a_tool_that_is_killed_ends_the_run() {
    let Some(bench) = Bench::new("killed") else { return };
    let _controller = bench.controller(&["Door", "Bcm"]);
    let mut door = bench.adapter("Door", &bench.folder.ecu("door", "run"));
    let bcm = bench.tool("Bcm", 0, "200", 1);
    until("the run has begun", || door.printed().lines().count() > 10);
    drop(bcm);
    assert_eq!(door.status(), 1);
    assert!(door.notes().contains("the run cannot go on: Bcm was lost"), "{}", door.notes());
}

#[test]
fn a_signal_ends_the_run_for_all() {
    for signal in ["INT", "TERM", "HUP"] {
        let Some(bench) = Bench::new(signal) else { return };
        let _controller = bench.controller(&["Door", "Bcm"]);
        let mut door = bench.adapter("Door", &bench.folder.ecu("door", "run"));
        let mut bcm = bench.tool("Bcm", 0, "200", 1);
        until("the run has begun", || door.printed().lines().count() > 10);
        door.signal(signal);
        assert_eq!((door.status(), bcm.status()), (0, 0), "{signal}: {}", door.notes());
        assert!(bcm.printed().ends_with("ended\n"));
    }
}

/// So that they close with the adapter, however it ends.
#[test]
fn the_ecu_does_not_hold_sil_kits_connections() {
    let Some(bench) = Bench::new("sockets") else { return };
    let door = bench.adapter("Door", &bench.folder.ecu("door", "run"));
    until("the adapter waits for the start", || door.notes().contains("waiting for"));
    let id = door.child.id();
    let ecu = std::fs::read_to_string(format!("/proc/{id}/task/{id}/children")).unwrap();
    let open = std::fs::read_dir(format!("/proc/{}/fd", ecu.trim())).unwrap();
    let open: Vec<_> = open.filter_map(|fd| std::fs::read_link(fd.unwrap().path()).ok()).collect();
    assert!(!open.is_empty() && !open.iter().any(|file| file.to_string_lossy().starts_with("socket:")), "{open:?}");
}

#[test]
fn a_frame_with_an_id_out_of_range_is_dropped() {
    let Some(bench) = Bench::new("range") else { return };
    let _controller = bench.controller(&["Door", "Bcm"]);
    let mut door = bench.adapter("Door", &bench.folder.ecu("door", "run"));
    let mut bcm = bench.tool("Bcm", 20, "80000123", 1);
    assert_eq!((bcm.status(), door.status()), (0, 0));
    assert!(door.notes().contains("dropped the Frame 80000123"), "{}", door.notes());
    assert!(!door.printed().contains(':'), "{}", door.printed());
}

#[test]
fn one_ecu_has_one_adapter() {
    let Some(bench) = Bench::new("twin") else { return };
    let manifest = bench.folder.ecu("door", "run");
    let door = bench.adapter("Door", &manifest);
    until("the adapter waits for the start", || door.notes().contains("waiting for"));
    let mut twin = bench.adapter("Twin", &manifest);
    assert_eq!(twin.status(), 1);
    assert!(twin.notes().contains("another program drives this ECU"), "{}", twin.notes());
}

#[test]
fn the_start_waits_for_all_and_says_so() {
    let Some(bench) = Bench::new("start") else { return };
    let mut door = bench.adapter("Door", &bench.folder.ecu("door", "run"));
    let command = format!("sil-kit-system-controller --connect-uri {} Door ", bench.uri);
    until("the note", || door.notes().contains(&command));
    assert_eq!(door.printed(), ""); // the ECU stands still
    door.signal("INT");
    assert_eq!(door.status(), 0);
}

/// It is not told so often that it never gets to its end.
#[test]
fn an_ecu_can_clean_up_when_it_is_stopped() {
    let Some(bench) = Bench::new("clean") else { return };
    let mut door = bench.adapter("Door", &bench.folder.ecu("door", "clean"));
    until("the adapter waits for the start", || door.notes().contains("waiting for"));
    door.signal("INT");
    assert_eq!((door.status(), door.printed().as_str()), (0, "cleaned\n"));
}

#[test]
fn an_ecu_that_does_not_start_is_an_error() {
    let Some(bench) = Bench::new("refused") else { return };
    let mut door = bench.adapter("Door", &bench.folder.ecu("door", "refuse"));
    assert_eq!(door.status(), 1);
    assert!(door.notes().ends_with("already runs\nsilkit-adapter: the ECU ended, with status 1\n"), "{}", door.notes());
}

/// Needs no SIL Kit.
#[test]
fn mistakes_of_the_user() {
    let folder = Folder::new("mistakes");
    let good = folder.ecu("door", "run");
    let good = good.to_str().unwrap();
    let bad = folder.0.join("bad.json");
    std::fs::write(&bad, r#"{"format": "netsim-ecu/1"}"#).unwrap();
    for (arguments, status, said) in [
        (vec![], 2, "--manifest is missing"),
        (vec!["--manifest", good, "--bus", "Body"], 2, "--bus must be BUS=NAME"),
        (vec!["--manifest", good, "--step-size", "0"], 2, "--step-size must be a number of ms"),
        (vec!["--manifest", good, "--trace"], 2, "unknown option --trace"),
        (vec!["--manifest", good, "--bus", "Chassis=CAN1"], 1, "--bus Chassis: the ECU is not on it"),
        (vec!["--manifest", bad.to_str().unwrap()], 1, "not an ECU Manifest of the format netsim-ecu/2"),
        (vec!["--manifest", good, "--library", "/no/libSilKit.so"], 1, "cannot load the SIL Kit library"),
    ] {
        let mut child = Command::new(ADAPTER).args(&arguments).stderr(Stdio::piped()).spawn().unwrap();
        let mut notes = String::new();
        child.stderr.take().unwrap().read_to_string(&mut notes).unwrap();
        assert_eq!(child.wait().unwrap().code(), Some(status), "{arguments:?}: {notes}");
        assert!(notes.contains(said), "{arguments:?}: {notes}");
    }
}
