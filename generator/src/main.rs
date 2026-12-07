// SPDX-License-Identifier: Apache-2.0
//! eac-config: the Config Generator (adr/0003, adr/0005, adr/0012). Knows no Domain and no Module.
//!
//!   eac-config generate --domains <dir> --module <dir>... --target <target.star> [--module-test] <config.star> <out-dir> [--check]
//!   eac-config test     --domains <dir> --module <dir>... [--covers <owner>] <test.star>...
//!   eac-config rules    --domains <dir> --module <dir>...

mod engine;
mod render;
#[cfg(test)]
mod testutil;

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use anyhow::{bail, Result};

use crate::engine::{Engine, ModuleInfo, Role};

const USAGE: &str = "usage:
  eac-config generate --domains <dir> --module <dir>... --target <target.star> [--module-test] <config.star> <out-dir> [--check]
  eac-config test     --domains <dir> --module <dir>... [--covers <owner>] <test.star>...
  eac-config rules    --domains <dir> --module <dir>...";

#[derive(Default)]
struct Args {
    command: String,
    domains: Option<PathBuf>,
    modules: Vec<PathBuf>,
    target: Option<PathBuf>,
    check: bool,
    module_test: bool,
    /// `test`: the Domain or Module whose every Rule a test must make fail.
    covers: Option<String>,
    positional: Vec<PathBuf>,
}

/// `args`: the command line without the program's name.
fn parse_args(args: impl IntoIterator<Item = String>) -> Result<Args> {
    let mut args = args.into_iter();
    let mut parsed = Args { command: args.next().unwrap_or_default(), ..Args::default() };
    while let Some(arg) = args.next() {
        let mut value = || args.next().map(PathBuf::from).ok_or_else(|| anyhow::anyhow!("{arg} needs a value"));
        match arg.as_str() {
            "--domains" => parsed.domains = Some(value()?),
            "--module" => parsed.modules.push(value()?),
            "--target" => parsed.target = Some(value()?),
            "--check" => parsed.check = true,
            "--module-test" => parsed.module_test = true,
            "--covers" => parsed.covers = Some(value()?.to_string_lossy().into_owned()),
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
    engine.validate()?;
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
    // The options of generate only: refused, not silently ignored.
    for (given, option) in
        [(args.target.is_some(), "--target"), (args.module_test, "--module-test"), (args.check, "--check")]
    {
        if given {
            bail!("{option} is an option of generate, not of test\n{USAGE}");
        }
    }
    if args.positional.is_empty() {
        bail!("{USAGE}");
    }
    let mut count = 0;
    let mut covered = BTreeSet::new();
    for file in &args.positional {
        // A fresh engine per file: test files do not share state.
        let engine = engine(args)?;
        let names = engine.run_test_file(file)?;
        count += names.len();
        covered.extend(engine.covered());
    }
    if let Some(owner) = &args.covers {
        let rules: Vec<String> =
            engine(args)?.rules()?.iter().filter(|r| &r.owner == owner).map(|r| r.label()).collect();
        if rules.is_empty() {
            bail!("--covers {owner}: it declares no Rule (is it a Domain, or a Module given with --module?)");
        }
        let untested: Vec<&String> = rules.iter().filter(|r| !covered.contains(*r)).collect();
        if !untested.is_empty() {
            let list = untested.iter().map(|r| r.as_str()).collect::<Vec<_>>().join(", ");
            bail!("Rules no test makes fail (assert_fails with a part of their error): {list}");
        }
        println!("eac-config: {count} tests passed, every Rule of {owner} tested");
    } else {
        println!("eac-config: {count} tests passed");
    }
    Ok(ExitCode::SUCCESS)
}

/// Lists every Rule: `<owner>/<name>`, what it reads, the AUTOSAR requirements it enforces.
fn rules(args: &Args) -> Result<ExitCode> {
    for rule in engine(args)?.rules()? {
        let autosar = if rule.autosar.is_empty() { "-".to_string() } else { rule.autosar.join(", ") };
        println!("{}\treads: {}\tautosar: {autosar}", rule.label(), rule.reads.join(", "));
    }
    Ok(ExitCode::SUCCESS)
}

/// `args`: the command line without the program's name.
fn run(args: impl IntoIterator<Item = String>) -> Result<ExitCode> {
    let args = parse_args(args)?;
    match args.command.as_str() {
        "--help" | "-h" => {
            println!("{USAGE}");
            Ok(ExitCode::SUCCESS)
        }
        "generate" => generate(&args),
        "test" => test(&args),
        "rules" => rules(&args),
        _ => bail!("{USAGE}"),
    }
}

fn main() -> ExitCode {
    run(std::env::args().skip(1)).unwrap_or_else(|e| {
        eprintln!("eac-config: error: {e:#}");
        ExitCode::FAILURE
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TempDir;

    /// A Domain `things` with two Rules, and test files that make each fail.
    fn world(dir: &TempDir) {
        dir.write(
            "domains/things/domain.star",
            "def thing(name, n = 0):\n    declare(\"thing\", name = name, n = n)\n",
        );
        dir.write(
            "domains/things/rules.star",
            r#"
def _not_negative(objects):
    for t in objects.thing:
        if t.n < 0:
            error(t, "thing `%s`: n must not be negative" % t.name)

def _named(objects):
    for t in objects.thing:
        if t.name == "":
            error(t, "a thing needs a name")

rule(name = "n-not-negative", reads = ["thing"], check = _not_negative)
rule(name = "named", reads = ["thing"], check = _named)
"#,
        );
        let fails = |config: &str, message: &str| {
            format!("def test_it():\n    assert_fails(lambda: validate_with(), {message:?})\n\ndef validate_with():\n    {config}\n    validate()\n")
        };
        dir.write("tests/negative.star", &fails("thing(\"a\", n = -1)", "must not be negative"));
        dir.write("tests/unnamed.star", &fails("thing(\"\")", "needs a name"));
        dir.write("tests/both.star", &fails("thing(\"\", n = -1)", "needs a name"));
    }

    fn covers(dir: &TempDir, owner: &str, files: &[&str]) -> Result<ExitCode> {
        test(&Args {
            command: "test".into(),
            domains: Some(dir.path().join("domains")),
            covers: Some(owner.into()),
            positional: files.iter().map(|f| dir.path().join("tests").join(f)).collect(),
            ..Args::default()
        })
    }

    fn error_of(result: Result<ExitCode>) -> String {
        format!("{:#}", result.expect_err("expected an error"))
    }

    #[test]
    fn covers_passes_when_the_test_files_together_make_every_rule_fail() {
        let dir = TempDir::new();
        world(&dir);
        assert_eq!(covers(&dir, "things", &["negative.star", "unnamed.star"]).expect("covered"), ExitCode::SUCCESS);
    }

    #[test]
    fn covers_names_every_rule_no_test_makes_fail() {
        let dir = TempDir::new();
        world(&dir);
        let message = error_of(covers(&dir, "things", &["negative.star"]));
        assert!(
            message.ends_with("Rules no test makes fail (assert_fails with a part of their error): things/named"),
            "{message}"
        );
    }

    #[test]
    fn covers_counts_only_the_rules_whose_error_is_asserted() {
        let dir = TempDir::new();
        world(&dir);
        // Both Rules fail, the test asserts the error of `named` only.
        let message = error_of(covers(&dir, "things", &["both.star"]));
        assert!(
            message
                .ends_with("Rules no test makes fail (assert_fails with a part of their error): things/n-not-negative"),
            "{message}"
        );
    }

    fn run_with(words: &[&str]) -> Result<ExitCode> {
        run(words.iter().map(|w| w.to_string()))
    }

    /// Issue #60: asking for help is not an error.
    #[test]
    fn help_prints_the_usage_and_succeeds() {
        for flag in ["--help", "-h"] {
            assert_eq!(run_with(&[flag]).expect("help"), ExitCode::SUCCESS, "{flag}");
        }
        assert!(error_of(run_with(&["frobnicate"])).contains("usage:"), "an unknown command stays an error");
    }

    /// Issue #60: `test` refuses the options of `generate` instead of ignoring them.
    #[test]
    fn test_refuses_the_options_of_generate() {
        let dir = TempDir::new();
        world(&dir);
        let domains = dir.path().join("domains").display().to_string();
        let file = dir.path().join("tests/negative.star").display().to_string();
        for option in [&["--target", "t.star"][..], &["--module-test"], &["--check"]] {
            let mut words = vec!["test", "--domains", &domains];
            words.extend_from_slice(option);
            words.push(&file);
            let message = error_of(run_with(&words));
            assert!(message.contains(option[0]) && message.contains("generate"), "{option:?}: {message}");
        }
        assert_eq!(run_with(&["test", "--domains", &domains, &file]).expect("passes"), ExitCode::SUCCESS);
    }

    #[test]
    fn covers_refuses_an_owner_with_no_rule() {
        let dir = TempDir::new();
        world(&dir);
        let message = error_of(covers(&dir, "Things", &["negative.star"]));
        assert!(message.contains("--covers Things: it declares no Rule"), "{message}");
    }
}
