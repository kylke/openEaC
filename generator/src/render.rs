// SPDX-License-Identifier: Apache-2.0
//! Renders what Module Generators ask for, and writes or checks the Config
//! directory (`generated/config/`), which the Config Generator owns as a whole:
//! one subdirectory per Module.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use minijinja::{Environment, Value};

use crate::engine::{FileRequest, ModuleInfo};

/// Rendered files: relative path (`<Module>/<file>`) -> contents.
pub type Files = BTreeMap<PathBuf, String>;

/// `{{ name | ljust(width) }}`: pads to a column width.
fn ljust(s: &str, width: usize) -> String {
    format!("{s:width$}")
}

/// `{{ objects | name_width }}`: length of the longest `.name`, to align columns.
fn name_width(objects: &Value) -> Result<usize, minijinja::Error> {
    let mut width = 0;
    for o in objects.try_iter()? {
        width = width.max(o.get_attr("name")?.as_str().map_or(0, str::len));
    }
    Ok(width)
}

fn environment(templates: &Path) -> Environment<'static> {
    let mut env = Environment::new();
    env.set_keep_trailing_newline(true);
    env.set_trim_blocks(true);
    env.set_lstrip_blocks(true);
    env.set_undefined_behavior(minijinja::UndefinedBehavior::Strict);
    env.add_filter("ljust", ljust);
    env.add_filter("name_width", name_width);
    env.set_loader(minijinja::path_loader(templates));
    env
}

/// JSON to a template value. Not through serde: with `serde_json`'s `arbitrary_precision`
/// (enabled by a dependency) numbers would serialize as wrapper objects.
fn template_value(v: &serde_json::Value) -> Value {
    match v {
        serde_json::Value::Null => Value::from(()),
        serde_json::Value::Bool(b) => Value::from(*b),
        serde_json::Value::Number(n) => match (n.as_i64(), n.as_u64()) {
            (Some(i), _) => Value::from(i),
            (None, Some(u)) => Value::from(u),
            _ => Value::from(n.as_f64().unwrap_or(f64::NAN)),
        },
        serde_json::Value::String(s) => Value::from(s.as_str()),
        serde_json::Value::Array(a) => Value::from(a.iter().map(template_value).collect::<Vec<_>>()),
        serde_json::Value::Object(m) => {
            Value::from(m.iter().map(|(k, v)| (k.clone(), template_value(v))).collect::<BTreeMap<_, _>>())
        }
    }
}

/// Renders every Module's files. `sources` names the input files in every header.
pub fn render<'a>(
    modules: impl IntoIterator<Item = &'a ModuleInfo>,
    requests: &BTreeMap<String, BTreeMap<String, FileRequest>>,
    sources: &str,
) -> Result<Files> {
    let mut files = Files::new();
    for module in modules {
        let env = environment(&module.templates_dir());
        for (file, request) in requests.get(&module.name).into_iter().flatten() {
            let ctx = minijinja::context! { sources => sources, ..template_value(&request.context) };
            let text = env
                .get_template(&request.template)
                .and_then(|t| t.render(ctx))
                .with_context(|| format!("Module {}: rendering {file} from {}", module.name, request.template))?;
            files.insert(Path::new(&module.name).join(file), text);
        }
    }
    Ok(files)
}

/// Every file under `dir`, as relative paths.
fn existing(dir: &Path) -> Result<Files> {
    fn walk(root: &Path, dir: &Path, files: &mut Files) -> Result<()> {
        for entry in std::fs::read_dir(dir).with_context(|| format!("reading {}", dir.display()))? {
            let path = entry?.path();
            if path.is_dir() {
                walk(root, &path, files)?;
            } else {
                let text = std::fs::read_to_string(&path).with_context(|| format!("reading {}", path.display()))?;
                files.insert(path.strip_prefix(root).expect("under root").to_path_buf(), text);
            }
        }
        Ok(())
    }
    let mut files = Files::new();
    if dir.exists() {
        walk(dir, dir, &mut files)?;
    }
    Ok(files)
}

/// Differences between the rendered Config and the directory, one line per file.
pub fn check(files: &Files, dir: &Path) -> Result<Vec<String>> {
    let on_disk = existing(dir)?;
    let mut problems = Vec::new();
    for (name, text) in files {
        match on_disk.get(name) {
            None => problems.push(format!("missing: {}", name.display())),
            Some(old) if old != text => problems.push(format!("differs: {}", name.display())),
            Some(_) => {}
        }
    }
    for name in on_disk.keys().filter(|n| !files.contains_key(*n)) {
        problems.push(format!("not generated: {}", name.display()));
    }
    Ok(problems)
}

/// Makes the directory hold exactly the rendered files. Unchanged files are left
/// untouched, so the build does not recompile them; empty directories are removed.
pub fn write(files: &Files, dir: &Path) -> Result<()> {
    let on_disk = existing(dir)?;
    for (name, text) in files {
        if on_disk.get(name) != Some(text) {
            let path = dir.join(name);
            std::fs::create_dir_all(path.parent().expect("file has a parent"))?;
            std::fs::write(&path, text).with_context(|| format!("writing {}", path.display()))?;
        }
    }
    for name in on_disk.keys().filter(|n| !files.contains_key(*n)) {
        let path = dir.join(name);
        std::fs::remove_file(&path).with_context(|| format!("removing {}", path.display()))?;
        if let Some(parent) = path.parent() {
            // Only succeeds when the Module's directory is now empty.
            let _ = std::fs::remove_dir(parent);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TempDir;

    fn files(entries: &[(&str, &str)]) -> Files {
        entries.iter().map(|(p, t)| (PathBuf::from(p), (*t).to_string())).collect()
    }

    #[test]
    fn check_names_missing_differing_and_extra_files() {
        let dir = TempDir::new();
        dir.write("M/same.h", "same");
        dir.write("M/old.h", "old");
        dir.write("N/stale.h", "stale");
        let wanted = files(&[("M/same.h", "same"), ("M/old.h", "new"), ("M/new.h", "new")]);
        let mut problems = check(&wanted, dir.path()).expect("check");
        problems.sort();
        assert_eq!(problems, ["differs: M/old.h", "missing: M/new.h", "not generated: N/stale.h"]);
    }

    #[test]
    fn check_of_a_missing_directory_lists_every_file() {
        let dir = TempDir::new();
        let problems = check(&files(&[("M/a.h", "a")]), &dir.path().join("none")).expect("check");
        assert_eq!(problems, ["missing: M/a.h"]);
    }

    #[test]
    fn write_keeps_unchanged_files_and_removes_stale_ones() {
        let dir = TempDir::new();
        let same = dir.write("M/same.h", "same");
        dir.write("M/old.h", "old");
        dir.write("N/stale.h", "stale");
        let before = std::fs::metadata(&same).and_then(|m| m.modified()).expect("mtime");
        std::thread::sleep(std::time::Duration::from_millis(20));
        write(&files(&[("M/same.h", "same"), ("M/old.h", "new"), ("M/new.h", "new")]), dir.path()).expect("write");
        let after = std::fs::metadata(&same).and_then(|m| m.modified()).expect("mtime");
        assert_eq!(before, after, "an unchanged file is not rewritten");
        assert_eq!(std::fs::read_to_string(dir.path().join("M/old.h")).expect("read"), "new");
        assert_eq!(std::fs::read_to_string(dir.path().join("M/new.h")).expect("read"), "new");
        assert!(!dir.path().join("N").exists(), "a Module directory left empty is removed");
        assert_eq!(
            check(&files(&[("M/same.h", "same"), ("M/old.h", "new"), ("M/new.h", "new")]), dir.path()).expect("check"),
            [] as [std::string::String; 0]
        );
    }

    #[test]
    fn templates_get_sources_and_strict_undefined() {
        let dir = TempDir::new();
        dir.write("M/module.toml", "[module]\nname = \"M\"\n");
        dir.write("M/generator/templates/a.h.j2", "/* {{ sources }} */ {{ n }}\n");
        dir.write("M/generator/templates/bad.h.j2", "{{ missing }}\n");
        let module = ModuleInfo::read(&dir.path().join("M")).expect("module.toml");
        let request = |template: &str| FileRequest { template: template.into(), context: serde_json::json!({"n": 3}) };
        let ok = BTreeMap::from([("M".to_string(), BTreeMap::from([("a.h".to_string(), request("a.h.j2"))]))]);
        let rendered = render([&module], &ok, "config.star and target.star").expect("render");
        assert_eq!(rendered[Path::new("M/a.h")], "/* config.star and target.star */ 3\n");
        let bad = BTreeMap::from([("M".to_string(), BTreeMap::from([("b.h".to_string(), request("bad.h.j2"))]))]);
        let message = format!("{:#}", render([&module], &bad, "").expect_err("undefined variable"));
        assert!(message.contains("Module M: rendering b.h from bad.h.j2"), "{message}");
    }

    /// Booleans print as `True`, as in Jinja: templates spell out what C needs (`STD_ON`).
    #[test]
    fn templates_align_names_and_get_every_json_value() {
        let dir = TempDir::new();
        dir.write("M/module.toml", "[module]\nname = \"M\"\n");
        dir.write(
            "M/generator/templates/t.h.j2",
            "{% set w = tasks | name_width %}\n{% for t in tasks %}\n#define {{ t.name | ljust(w) }} {{ t.id }}\n{% endfor %}\n\
             {{ none | name_width }} {{ max }} {{ min }} {{ half }} {{ on }} {{ nothing is none }} {{ nested.list[1] }}\n",
        );
        let module = ModuleInfo::read(&dir.path().join("M")).expect("module.toml");
        let context = serde_json::json!({
            "tasks": [{"name": "Init", "id": 0}, {"name": "Background", "id": 1}],
            "none": [],
            "max": u64::MAX,
            "min": i64::MIN,
            "half": 0.5,
            "on": true,
            "nothing": null,
            "nested": {"list": ["a", "b"]},
        });
        let request = FileRequest { template: "t.h.j2".into(), context };
        let requests = BTreeMap::from([("M".to_string(), BTreeMap::from([("t.h".to_string(), request)]))]);
        let rendered = render([&module], &requests, "").expect("render");
        assert_eq!(
            rendered[Path::new("M/t.h")],
            "#define Init       0\n#define Background 1\n0 18446744073709551615 -9223372036854775808 0.5 True True b\n"
        );
    }
}
