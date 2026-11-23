// SPDX-License-Identifier: Apache-2.0
//! eac-config: the Config Generator (adr/0003, adr/0005). Knows no Domain and no Module.
//!
//!   eac-config generate --domains <dir> --module <dir>... --target <target.star> [--module-test] <config.star> <out-dir> [--check]
//!   eac-config test     --domains <dir> --module <dir>... <test.star>...

mod engine;
mod render;
#[cfg(test)]
mod testutil;

use std::path::{Path, PathBuf};
use std::process::ExitCode;

use anyhow::{bail, Result};

use crate::engine::{Engine, ModuleInfo, Role};

const USAGE: &str = "usage:
  eac-config generate --domains <dir> --module <dir>... --target <target.star> [--module-test] <config.star> <out-dir> [--check]
  eac-config test     --domains <dir> --module <dir>... <test.star>...";

#[derive(Default)]
struct Args {
    command: String,
    domains: Option<PathBuf>,
    modules: Vec<PathBuf>,
    target: Option<PathBuf>,
    check: bool,
    module_test: bool,
    positional: Vec<PathBuf>,
}

fn parse_args() -> Result<Args> {
    let mut args = std::env::args().skip(1);
    let mut parsed = Args { command: args.next().unwrap_or_default(), ..Args::default() };
    while let Some(arg) = args.next() {
        let mut value = || args.next().map(PathBuf::from).ok_or_else(|| anyhow::anyhow!("{arg} needs a value"));
        match arg.as_str() {
            "--domains" => parsed.domains = Some(value()?),
            "--module" => parsed.modules.push(value()?),
            "--target" => parsed.target = Some(value()?),
            "--check" => parsed.check = true,
            "--module-test" => parsed.module_test = true,
            _ if arg.starts_with("--") => bail!("unknown option {arg}\n{USAGE}"),
            _ => parsed.positional.push(PathBuf::from(arg)),
        }
    }
    Ok(parsed)
}

fn file_name(path: &Path) -> String {
    path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

fn engine(args: &Args) -> Result<Engine> {
    let Some(domains) = &args.domains else { bail!("--domains is required\n{USAGE}") };
    let modules = args.modules.iter().map(|d| ModuleInfo::read(d)).collect::<Result<Vec<_>>>()?;
    Engine::new(domains, modules)
}

fn generate(args: &Args) -> Result<ExitCode> {
    let (Some(target), [config, out_dir]) = (&args.target, args.positional.as_slice()) else {
        bail!("{USAGE}");
    };
    let engine = engine(args)?;
    engine.set_module_test(args.module_test);
    engine.run_file(target, Role::Target)?;
    engine.run_file(config, Role::Config)?;
    let requests = engine.generate()?;
    // File names only: the output must not depend on where the generator runs from.
    let sources = format!("{} and {}", file_name(config), file_name(target));
    let files = render::render(engine.modules(), &requests, &sources)?;
    if args.check {
        let problems = render::check(&files, out_dir)?;
        if !problems.is_empty() {
            eprintln!("eac-config: {} is not up to date with {} (regenerate it):", out_dir.display(), config.display());
            for p in problems {
                eprintln!("  {p}");
            }
            return Ok(ExitCode::FAILURE);
        }
    } else {
        render::write(&files, out_dir)?;
    }
    Ok(ExitCode::SUCCESS)
}

fn test(args: &Args) -> Result<ExitCode> {
    if args.positional.is_empty() {
        bail!("{USAGE}");
    }
    let mut count = 0;
    for file in &args.positional {
        // A fresh engine per file: test files do not share state.
        let engine = engine(args)?;
        let names = engine.run_test_file(file)?;
        count += names.len();
    }
    println!("eac-config: {count} tests passed");
    Ok(ExitCode::SUCCESS)
}

fn main() -> ExitCode {
    let run = || -> Result<ExitCode> {
        let args = parse_args()?;
        match args.command.as_str() {
            "generate" => generate(&args),
            "test" => test(&args),
            _ => bail!("{USAGE}"),
        }
    };
    run().unwrap_or_else(|e| {
        eprintln!("eac-config: error: {e:#}");
        ExitCode::FAILURE
    })
}
