// SPDX-License-Identifier: Apache-2.0
//! exs-config: Config Generator (see adr/0003).
//!
//!   exs-config <config.star> <out-dir>

mod emit;
mod model;
mod source;

use std::path::PathBuf;
use std::process::ExitCode;

use anyhow::{bail, Result};

fn run() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [source, out_dir] = args.as_slice() else {
        bail!("usage: exs-config <config.star> <out-dir>");
    };
    let source = PathBuf::from(source);
    let app = model::Application::from_decls(source::evaluate(&source)?)?;
    let source_name = source.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let files = emit::render(&app, &source_name)?;
    emit::write(&files, &PathBuf::from(out_dir))
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("exs-config: error: {e:#}");
            ExitCode::FAILURE
        }
    }
}
