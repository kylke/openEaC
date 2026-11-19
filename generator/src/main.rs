// SPDX-License-Identifier: Apache-2.0
//! exs-config: Config Generator (see adr/0003).
//!
//!   exs-config --target <target.star> <config.star> <config-dir>           write the Config
//!   exs-config --target <target.star> --check <config.star> <config-dir>   fail if it is not up to date

mod emit;
mod model;
mod source;

use std::path::{Path, PathBuf};
use std::process::ExitCode;

use anyhow::{bail, Result};

const USAGE: &str = "usage: exs-config --target <target.star> [--check] <config.star> <config-dir>";

struct Args {
    target: PathBuf,
    check: bool,
    config: PathBuf,
    out_dir: PathBuf,
}

fn parse_args() -> Result<Args> {
    let mut target = None;
    let mut check = false;
    let mut positional = Vec::new();
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--target" => target = args.next().map(PathBuf::from),
            "--check" => check = true,
            _ if arg.starts_with("--") => bail!("unknown option {arg}\n{USAGE}"),
            _ => positional.push(PathBuf::from(arg)),
        }
    }
    let (Some(target), [config, out_dir]) = (target, positional.as_slice()) else {
        bail!("{USAGE}");
    };
    Ok(Args { target, check, config: config.clone(), out_dir: out_dir.clone() })
}

fn file_name(path: &Path) -> String {
    path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

fn run() -> Result<ExitCode> {
    let args = parse_args()?;
    let os = model::Os::from_decls(source::evaluate(&args.target, &args.config)?)?;
    // File names only: the output must not depend on where the generator runs from.
    let sources = format!("{} and {}", file_name(&args.config), file_name(&args.target));
    let files = emit::render(&os, &sources)?;
    if args.check {
        let problems = emit::check(&files, &args.out_dir)?;
        if !problems.is_empty() {
            eprintln!(
                "exs-config: {} is not up to date with {} (regenerate it):",
                args.out_dir.display(),
                args.config.display()
            );
            for p in problems {
                eprintln!("  {p}");
            }
            return Ok(ExitCode::FAILURE);
        }
    } else {
        emit::write(&files, &args.out_dir)?;
    }
    Ok(ExitCode::SUCCESS)
}

fn main() -> ExitCode {
    run().unwrap_or_else(|e| {
        eprintln!("exs-config: error: {e:#}");
        ExitCode::FAILURE
    })
}
