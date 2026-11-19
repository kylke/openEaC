// SPDX-License-Identifier: Apache-2.0
//! Renders the Config's C files from one template per file, writes them into the
//! Config directory (which the Config Generator owns as a whole), or checks that
//! the directory already holds exactly them.

use std::collections::BTreeMap;
use std::path::Path;

use anyhow::{Context, Result};
use minijinja::{context, Environment, Value};

use crate::model::Os;

macro_rules! templates {
    ($($file:literal),* $(,)?) => {
        &[$(($file, include_str!(concat!("../templates/os/", $file, ".j2")))),*]
    };
}

/// Config files with content, by the file name they produce.
const OS_TEMPLATES: &[(&str, &str)] = templates![
    "Os_Cfg.h",
    "Os_Cfg.c",
    "Os_Cfg_S.h",
    "Os_CfgData.h",
    "Os_Core_CfgData.h",
    "Os_Task_Cfg.h",
    "Os_Task_Cfg.c",
    "Os_Task_CfgData.h",
    "Os_Event_Cfg.h",
    "Os_Event_CfgData.h",
    "Os_Counter_Cfg.h",
    "Os_Counter_Cfg.c",
    "Os_Counter_CfgData.h",
    "Os_Alarm_Cfg.h",
    "Os_Alarm_Cfg.c",
    "Os_Alarm_CfgData.h",
    "Os_Interrupt_Cfg.h",
    "Os_Interrupt_Cfg.c",
    "Os_Interrupt_CfgData.h",
    "Os_Debug_Cfg.h",
];

/// Headers the Upstream kernel includes for features this Config does not use.
const EMPTY_CFGDATA: &[&str] = &[
    "Os_Appl_CfgData.h",
    "Os_Debug_CfgData.h",
    "Os_Mprot_CfgData.h",
    "Os_Osm_CfgData.h",
    "Os_Peripheral_CfgData.h",
    "Os_ReadyQue_CfgData.h",
    "Os_Resource_CfgData.h",
    "Os_ScheduleTable_CfgData.h",
    "Os_Spinlock_CfgData.h",
    "Os_Tprot_CfgData.h",
    "Os_TrustedFunc_CfgData.h",
];

const EMPTY_CFGDATA_TEMPLATE: &str = include_str!("../templates/os/empty_CfgData.h.j2");

/// `{{ name | ljust(width) }}`: pads to a column width.
fn ljust(s: String, width: usize) -> String {
    format!("{s:width$}")
}

/// `{{ objects | name_width }}`: length of the longest `.name`, to align columns.
fn name_width(objects: Value) -> Result<usize, minijinja::Error> {
    let mut width = 0;
    for o in objects.try_iter()? {
        width = width.max(o.get_attr("name")?.as_str().map_or(0, str::len));
    }
    Ok(width)
}

/// Renders every Config file, keyed by file name.
pub fn render(os: &Os, sources: &str) -> Result<BTreeMap<String, String>> {
    let mut env = Environment::new();
    env.set_keep_trailing_newline(true);
    env.set_trim_blocks(true);
    env.set_lstrip_blocks(true);
    env.set_undefined_behavior(minijinja::UndefinedBehavior::Strict);
    env.add_filter("ljust", ljust);
    env.add_filter("name_width", name_width);
    for (name, text) in OS_TEMPLATES {
        env.add_template(name, text)?;
    }
    env.add_template("empty_CfgData.h", EMPTY_CFGDATA_TEMPLATE)?;

    let ctx = context! { sources => sources, ..Value::from_serialize(os) };
    let mut files = BTreeMap::new();
    for (name, _) in OS_TEMPLATES {
        let text = env.get_template(name)?.render(&ctx).with_context(|| format!("rendering {name}"))?;
        files.insert(name.to_string(), text);
    }
    for name in EMPTY_CFGDATA {
        let guard = name.trim_end_matches(".h").to_uppercase() + "_H";
        let text = env
            .get_template("empty_CfgData.h")?
            .render(context! { sources => sources, guard => guard })
            .with_context(|| format!("rendering {name}"))?;
        files.insert(name.to_string(), text);
    }
    Ok(files)
}

/// C sources and headers currently in the Config directory.
fn existing(dir: &Path) -> Result<BTreeMap<String, String>> {
    let mut files = BTreeMap::new();
    if !dir.exists() {
        return Ok(files);
    }
    for entry in std::fs::read_dir(dir).with_context(|| format!("reading {}", dir.display()))? {
        let path = entry?.path();
        let is_c = matches!(path.extension().and_then(|e| e.to_str()), Some("c" | "h"));
        if path.is_file() && is_c {
            let name = path.file_name().expect("file has a name").to_string_lossy().into_owned();
            let text = std::fs::read_to_string(&path).with_context(|| format!("reading {}", path.display()))?;
            files.insert(name, text);
        }
    }
    Ok(files)
}

/// Differences between the rendered Config and the directory, one line per file.
pub fn check(files: &BTreeMap<String, String>, dir: &Path) -> Result<Vec<String>> {
    let on_disk = existing(dir)?;
    let mut problems = Vec::new();
    for (name, text) in files {
        match on_disk.get(name) {
            None => problems.push(format!("missing: {name}")),
            Some(old) if old != text => problems.push(format!("differs: {name}")),
            Some(_) => {}
        }
    }
    for name in on_disk.keys().filter(|n| !files.contains_key(*n)) {
        problems.push(format!("not generated: {name}"));
    }
    Ok(problems)
}

/// Makes the directory hold exactly the rendered files. Unchanged files are left
/// untouched, so the build does not recompile them.
pub fn write(files: &BTreeMap<String, String>, dir: &Path) -> Result<()> {
    std::fs::create_dir_all(dir).with_context(|| format!("creating {}", dir.display()))?;
    let on_disk = existing(dir)?;
    for (name, text) in files {
        if on_disk.get(name) != Some(text) {
            let path = dir.join(name);
            std::fs::write(&path, text).with_context(|| format!("writing {}", path.display()))?;
        }
    }
    for name in on_disk.keys().filter(|n| !files.contains_key(*n)) {
        let path = dir.join(name);
        std::fs::remove_file(&path).with_context(|| format!("removing {}", path.display()))?;
    }
    Ok(())
}
