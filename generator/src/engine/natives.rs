// SPDX-License-Identifier: Apache-2.0
//! The built-ins the engine adds to Starlark: those of the Domains and the Module
//! Generators (`declare`, `error`, `rule`, `generator`, ...) and those of the
//! test files (`assert_eq`, `assert_fails`, `validate`, `generate`, ...).

use anyhow::{anyhow, bail, Result};
use starlark::environment::GlobalsBuilder;
use starlark::eval::Evaluator;
use starlark::starlark_module;
use starlark::values::dict::DictRef;
use starlark::values::list::{AllocList, ListRef};
use starlark::values::none::NoneType;
use starlark::values::tuple::AllocTuple;
use starlark::values::Value;

use super::{Engine, Failure, Object, Phase, Role};
fn engine<'a>(eval: &Evaluator<'_, 'a, '_>) -> &'a Engine {
    eval.extra.and_then(|e| e.downcast_ref::<Engine>()).expect("Starlark evaluated outside the Engine")
}

/// `file:line:col` of the innermost Config Source (or Target Description, or test)
/// frame on the call stack: where the user wrote the call. With none (the engine
/// called a Rule or a Module Generator), the file run for the current role.
fn user_location(eval: &Evaluator) -> String {
    let engine = engine(eval);
    let library = engine.library_files.borrow();
    eval.call_stack()
        .frames
        .iter()
        .rev()
        .filter_map(|f| f.location.as_ref())
        .find(|l| !library.contains(l.filename()))
        .map(ToString::to_string)
        .or_else(|| engine.sources.borrow().get(&engine.role.get()).cloned())
        .unwrap_or_else(|| "<generator>".into())
}

fn report(eval: &Evaluator, message: String) -> anyhow::Error {
    let mut reported = engine(eval).reported.borrow_mut();
    if reported.is_none() {
        *reported = Some(message.clone());
    }
    anyhow!(message)
}

/// The strings of a Starlark list, or an error naming `what`.
pub(super) fn strings(value: Value, what: &str) -> Result<Vec<String>> {
    let list = ListRef::from_value(value).ok_or_else(|| anyhow!("{what} must be a list of strings"))?;
    list.iter()
        .map(|v| v.unpack_str().map(str::to_string).ok_or_else(|| anyhow!("{what} must be a list of strings")))
        .collect()
}

/// Adds `entry` to what the file being evaluated declares (its module's extra value).
fn declare_entry<'v>(eval: &mut Evaluator<'v, '_, '_>, entry: Value<'v>) {
    let module = eval.module();
    let mut items: Vec<Value<'v>> =
        module.extra_value().and_then(ListRef::from_value).map(|l| l.iter().collect()).unwrap_or_default();
    items.push(entry);
    module.set_extra_value(eval.heap().alloc(AllocList(items)));
}

/// The name of the Domain or Module Generator file being evaluated, if any.
fn evaluating_file(eval: &Evaluator) -> Option<String> {
    engine(eval).evaluating.borrow().last().and_then(|p| p.file_name()).map(|n| n.to_string_lossy().into_owned())
}

/// Natives available to Domains and Module Generators.
#[starlark_module]
pub(super) fn lib_natives(builder: &mut GlobalsBuilder) {
    /// Records an object of `kind`, with the location of the Config Source call.
    fn declare<'v>(
        #[starlark(require = pos)] kind: String,
        #[starlark(kwargs)] fields: DictRef<'v>,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        let mut map = serde_json::Map::new();
        for (k, v) in fields.iter() {
            let key = k.unpack_str().expect("kwargs keys are strings").to_string();
            map.insert(key, v.to_json_value()?);
        }
        map.insert("kind".into(), kind.clone().into());
        map.insert("location".into(), user_location(eval).into());
        map.insert("role".into(), engine(eval).role.get().name().into());
        let engine = engine(eval);
        engine.objects.borrow_mut().push(Object { kind, fields: map });
        engine.validated.borrow_mut().clear();
        Ok(NoneType)
    }

    /// Reports `message`, located at `at` (an object, or None for the current
    /// Config Source call). In a Rule, the error is recorded and the Rule goes on;
    /// in a built-in, it stops there; in a Module Generator, it is refused.
    fn error<'v>(
        #[starlark(require = pos)] at: Value<'v>,
        #[starlark(require = pos)] message: String,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        let location = if at.is_none() {
            user_location(eval)
        } else {
            at.get_attr("location", eval.heap())
                .map_err(|e| anyhow!("{e}"))?
                .and_then(|l| l.unpack_str().map(str::to_string))
                .unwrap_or_else(|| "<unknown>".into())
        };
        let engine = engine(eval);
        let running = engine.running.borrow().clone().unwrap_or_default();
        match engine.phase.get() {
            Phase::Evaluate => Err(report(eval, format!("{location}: {message}"))),
            Phase::Validate => {
                engine.failures.borrow_mut().push(Failure { location, message, rule: running });
                Ok(NoneType)
            }
            Phase::Generate => Err(report(
                eval,
                format!(
                    "{location}: {message}\nModule Generator {running} reported this during Generation: \
                     a condition on the Config Source is a Rule, in its rules.star (adr/0012)"
                ),
            )),
        }
    }

    /// Declares a Rule (only in a `rules.star`): `check(objects)` reports what is
    /// wrong with `error(obj, msg)`; `objects.<kind>` is the list of the objects
    /// of each kind in `reads`, and the only kinds it can see. `autosar`: the
    /// AUTOSAR requirements it enforces, if any.
    fn rule<'v>(
        #[starlark(require = named)] name: String,
        #[starlark(require = named)] reads: Value<'v>,
        #[starlark(require = named)] check: Value<'v>,
        #[starlark(require = named)] autosar: Option<Value<'v>>,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        if evaluating_file(eval).as_deref() != Some("rules.star") {
            bail!("rule() belongs in a rules.star (adr/0012)");
        }
        let valid = !name.is_empty() && name.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-');
        if !valid {
            bail!("rule `{name}`: a name is lowercase letters, digits and `-`");
        }
        strings(reads, &format!("rule `{name}`: reads"))?;
        let autosar = autosar.unwrap_or_else(|| eval.heap().alloc(AllocList::EMPTY));
        strings(autosar, &format!("rule `{name}`: autosar"))?;
        if check.get_type() != "function" {
            bail!("rule `{name}`: check must be a function of objects");
        }
        let heap = eval.heap();
        let entry = heap.alloc(AllocTuple([heap.alloc("rule"), heap.alloc(name), reads, autosar, check]));
        declare_entry(eval, entry);
        Ok(NoneType)
    }

    /// Declares the Module Generator (only in a `module.star`, once): `generate(objects)`
    /// returns the files to write; `objects.<kind>` as for a Rule.
    fn generator<'v>(
        #[starlark(require = named)] reads: Value<'v>,
        #[starlark(require = named)] generate: Value<'v>,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        if evaluating_file(eval).as_deref() != Some("module.star") {
            bail!("generator() belongs in a Module Generator's module.star");
        }
        if eval.module().extra_value().is_some() {
            bail!("generator() called more than once");
        }
        strings(reads, "generator: reads")?;
        if generate.get_type() != "function" {
            bail!("generator: generate must be a function of objects");
        }
        let heap = eval.heap();
        let entry = heap.alloc(AllocTuple([heap.alloc("generator"), reads, generate]));
        declare_entry(eval, entry);
        Ok(NoneType)
    }

    /// `"target"`, `"config"` or `"test"`: what kind of file is being evaluated.
    #[allow(clippy::unnecessary_wraps)] // the form #[starlark_module] expects
    fn source_role(eval: &mut Evaluator) -> anyhow::Result<String> {
        Ok(engine(eval).role.get().name().to_string())
    }

    /// Names of the configured Modules (those with a Module Generator) in this run,
    /// sorted: lets a Module Generator derive settings from its neighbours.
    #[allow(clippy::unnecessary_wraps)] // the form #[starlark_module] expects
    fn modules(eval: &mut Evaluator) -> anyhow::Result<Vec<String>> {
        let engine = engine(eval);
        if let Some(names) = engine.test_modules.borrow().as_ref() {
            return Ok(names.clone());
        }
        Ok(engine.modules.keys().cloned().collect())
    }

    /// Whether the Application is a Module Test (adr/0010: it has no bus, and the
    /// Target's drivers are not linked into it) rather than an ECU Application.
    #[allow(clippy::unnecessary_wraps)] // the form #[starlark_module] expects
    fn module_test(eval: &mut Evaluator) -> anyhow::Result<bool> {
        Ok(engine(eval).module_test.get())
    }

    /// Hexadecimal literal without suffix, e.g. `hex(16)` == `"0x10"`, for any
    /// non-negative integer (a 64-bit value included).
    fn hex<'v>(#[starlark(require = pos)] value: Value<'v>) -> anyhow::Result<String> {
        let number = (value.get_type() == "int").then(|| value.to_repr().parse::<u128>().ok()).flatten();
        let Some(number) = number else {
            bail!("hex() needs a non-negative integer, got {}", value.to_repr());
        };
        Ok(format!("{number:#x}"))
    }

    /// Whether `name` is a C identifier (letters, digits, `_`; not starting with a
    /// digit), the form of every name a Config turns into a symbol.
    #[allow(clippy::unnecessary_wraps)] // the form #[starlark_module] expects
    fn is_c_identifier(#[starlark(require = pos)] name: &str) -> anyhow::Result<bool> {
        let mut chars = name.chars();
        let first_ok = chars.next().is_some_and(|c| c.is_ascii_alphabetic() || c == '_');
        Ok(first_ok && chars.all(|c| c.is_ascii_alphanumeric() || c == '_'))
    }
}

/// Natives available to test files.
#[starlark_module]
pub(super) fn test_natives(builder: &mut GlobalsBuilder) {
    fn assert_eq<'v>(
        #[starlark(require = pos)] actual: Value<'v>,
        #[starlark(require = pos)] expected: Value<'v>,
    ) -> anyhow::Result<NoneType> {
        if !actual.equals(expected).map_err(|e| anyhow!("{e}"))? {
            bail!("assert_eq failed:\n  actual:   {}\n  expected: {}", actual.to_repr(), expected.to_repr());
        }
        Ok(NoneType)
    }

    /// Calls `fn` and expects it to fail with an error containing `message`. A Rule
    /// whose error contains it counts as tested (`eac-config test --covers`).
    fn assert_fails<'v>(
        #[starlark(require = pos)] function: Value<'v>,
        #[starlark(require = pos)] message: String,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        engine(eval).failures.borrow_mut().clear();
        let result = eval.eval_function(function, &[], &[]);
        let engine = engine(eval);
        let reported = engine.reported.borrow_mut().take();
        let failures = std::mem::take(&mut *engine.failures.borrow_mut());
        match result {
            Ok(_) => bail!("expected a failure containing {message:?}, but it succeeded"),
            Err(e) => {
                let text = reported.unwrap_or_else(|| error_text(&e));
                if !text.contains(&message) {
                    bail!("expected a failure containing {message:?}, got:\n{text}");
                }
                for f in failures.iter().filter(|f| f.text().contains(&message)) {
                    engine.covered.borrow_mut().insert(f.rule.clone());
                }
            }
        }
        Ok(NoneType)
    }

    /// Makes the Application of this test a Module Test, or not (`module_test()`);
    /// Modules validated before must be validated again (their Rules may ask).
    #[allow(clippy::unnecessary_wraps)] // the form #[starlark_module] expects
    fn set_module_test(#[starlark(require = pos)] value: bool, eval: &mut Evaluator) -> anyhow::Result<NoneType> {
        engine(eval).set_module_test(value);
        Ok(NoneType)
    }

    /// Calls `function` as a Config Source would: what it declares has the role
    /// `config` (`source_role()`).
    fn config_source<'v>(
        #[starlark(require = pos)] function: Value<'v>,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        let engine = engine(eval);
        engine.role.set(Role::Config);
        let result = eval.eval_function(function, &[], &[]);
        engine.role.set(Role::Test);
        result.map_err(|e| anyhow!("{e}"))?;
        Ok(NoneType)
    }

    /// Makes `modules()` return `names` in this test: the Application has only
    /// those of the Modules of the run.
    fn set_modules<'v>(
        #[starlark(require = pos)] names: Value<'v>,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        let names = strings(names, "set_modules")?;
        let engine = engine(eval);
        if let Some(unknown) = names.iter().find(|n| !engine.modules.contains_key(*n)) {
            bail!("set_modules: {unknown} is not a Module of this run");
        }
        *engine.test_modules.borrow_mut() = Some(names);
        engine.validated.borrow_mut().clear();
        Ok(NoneType)
    }

    /// Validates the objects declared so far: every Domain's Rules, and with
    /// `module`, that Module's and those of the Modules in its depends.
    fn validate(#[starlark(require = pos)] module: Option<String>, eval: &mut Evaluator) -> anyhow::Result<NoneType> {
        engine(eval).validate_modules(module.as_slice())?;
        Ok(NoneType)
    }

    /// Validates `module` (as `validate(module)`), then runs its Module Generator;
    /// returns what its `generate()` returns (as plain data).
    fn generate<'v>(
        #[starlark(require = pos)] module: String,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<Value<'v>> {
        let engine = engine(eval);
        engine.validate_modules(std::slice::from_ref(&module))?;
        let files = engine.call_generate(&module)?;
        Ok(eval.heap().alloc(files))
    }
}

/// What `assert_fails` matches in an error no Rule reported: the traceback's
/// locations and the error itself, not the source lines Starlark quotes (they
/// hold the asserted message whenever `assert_fails` is written on one line).
fn error_text(e: &starlark::Error) -> String {
    let mut text = String::new();
    let mut caller = "<module>";
    for frame in &e.call_stack().frames {
        if let Some(location) = &frame.location {
            text.push_str(&format!("* {}, in {caller}\n", location.resolve().begin_file_line()));
        }
        caller = &frame.name;
    }
    if let Some(span) = e.span() {
        text.push_str(&format!("{}\n", span.resolve()));
    }
    text.push_str(&e.kind().to_string());
    text
}
