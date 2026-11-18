// SPDX-License-Identifier: Apache-2.0
//! Writes the Config's C files from one template per Upstream module.

use std::path::Path;

use anyhow::{Context, Result};
use minijinja::{context, Environment};

use crate::model::Application;

/// Templates compiled into the binary, keyed by the file name they produce.
const OS_TEMPLATES: &[(&str, &str)] = &[("Os_Task_Cfg.h", include_str!("../templates/os/Os_Task_Cfg.h.j2"))];

/// Renders every Config file into memory, as (file name, contents), in a fixed order.
pub fn render(app: &Application, source_name: &str) -> Result<Vec<(String, String)>> {
    let mut env = Environment::new();
    env.set_keep_trailing_newline(true);
    env.set_trim_blocks(true);
    env.set_lstrip_blocks(true);
    for (name, text) in OS_TEMPLATES {
        env.add_template(name, text)?;
    }
    let width = app.tasks.iter().map(|t| t.name.len()).max().unwrap_or(0);
    let tasks: Vec<_> = app
        .tasks
        .iter()
        .map(|t| context! { padded_name => format!("{:width$}", t.name), ..minijinja::Value::from_serialize(t) })
        .collect();
    let ctx = context! { source => source_name, tasks => tasks };
    OS_TEMPLATES
        .iter()
        .map(|(name, _)| {
            let text = env.get_template(name)?.render(&ctx).with_context(|| format!("rendering {name}"))?;
            Ok((name.to_string(), text))
        })
        .collect()
}

/// Writes rendered files into `out_dir`.
pub fn write(files: &[(String, String)], out_dir: &Path) -> Result<()> {
    std::fs::create_dir_all(out_dir).with_context(|| format!("creating {}", out_dir.display()))?;
    for (name, text) in files {
        let path = out_dir.join(name);
        std::fs::write(&path, text).with_context(|| format!("writing {}", path.display()))?;
    }
    Ok(())
}
