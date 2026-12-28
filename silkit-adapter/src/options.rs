// SPDX-License-Identifier: Apache-2.0
//! The command line.

use std::path::PathBuf;

pub const HELP: &str = "\
Joins one openEaC ECU Application to SIL Kit's CAN buses and clock.

usage: silkit-adapter --manifest FILE [--bus BUS=NAME ...] [--registry URI]
                      [--name NAME] [--step-size MS] [--library FILE]

  --manifest FILE   the ECU Manifest of the ECU: the adapter starts and ends it
  --bus BUS=NAME    a bus's name on SIL Kit, when it is another (repeatable)
  --registry URI    SIL Kit's registry (default silkit://localhost:8500)
  --name NAME       the ECU's name on SIL Kit (default: the manifest's)
  --step-size MS    the size of a Step (default 1)
  --library FILE    SIL Kit's libSilKit.so (default: the system's)
";

pub struct Options {
    pub manifest: PathBuf,
    /// (bus, its name on SIL Kit)
    buses: Vec<(String, String)>,
    pub registry: String,
    pub name: Option<String>,
    pub step_ns: u64,
    pub library: Option<PathBuf>,
}

impl Options {
    /// `None`: the user asked for help.
    pub fn parse(mut arguments: impl Iterator<Item = String>) -> Result<Option<Options>, String> {
        let mut manifest = None;
        let mut options = Options {
            manifest: PathBuf::new(),
            buses: Vec::new(),
            registry: "silkit://localhost:8500".into(),
            name: None,
            step_ns: 1_000_000,
            library: None,
        };
        while let Some(option) = arguments.next() {
            if option == "--help" || option == "-h" {
                return Ok(None);
            }
            let known = ["--manifest", "--bus", "--registry", "--name", "--step-size", "--library"];
            if !known.contains(&option.as_str()) {
                return Err(format!("unknown option {option}"));
            }
            let value = arguments.next().filter(|v| !v.is_empty()).ok_or(format!("{option} needs a value"))?;
            match option.as_str() {
                "--manifest" => manifest = Some(value.into()),
                "--bus" => match value.split_once('=') {
                    Some((bus, name)) if !bus.is_empty() && !name.is_empty() => {
                        options.buses.push((bus.into(), name.into()));
                    }
                    _ => return Err("--bus must be BUS=NAME".into()),
                },
                "--registry" => options.registry = value,
                "--name" => options.name = Some(value),
                "--step-size" => match value.parse::<f64>() {
                    Ok(ms) if (0.1..=1000.0).contains(&ms) => options.step_ns = (ms * 1e6).round() as u64,
                    _ => return Err("--step-size must be a number of ms from 0.1 to 1000".into()),
                },
                _ => options.library = Some(value.into()),
            }
        }
        options.manifest = manifest.ok_or("--manifest is missing")?;
        Ok(Some(options))
    }

    /// The names on SIL Kit of the ECU's buses, in their order.
    pub fn names_of(&self, buses: &[(String, u8)]) -> Result<Vec<String>, String> {
        if let Some((bus, _)) = self.buses.iter().find(|(bus, _)| !buses.iter().any(|(b, _)| b == bus)) {
            return Err(format!("--bus {bus}: the ECU is not on it"));
        }
        let name = |bus: &String| self.buses.iter().find(|(b, _)| b == bus).map_or(bus, |(_, name)| name).clone();
        Ok(buses.iter().map(|(bus, _)| name(bus)).collect())
    }
}
