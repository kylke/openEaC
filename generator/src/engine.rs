// SPDX-License-Identifier: Apache-2.0
//! The Starlark world of the Config Generator (adr/0005, adr/0012).
//!
//! The generator knows no Domain and no Module by name. It
//! - evaluates every Domain (`domains/<name>/domain.star`); their public functions
//!   become the built-ins of Target Descriptions and Config Sources;
//! - evaluates the Target Description and the Config Source, collecting the objects
//!   the built-ins `declare()`, each with the Config Source line that declared it;
//! - Validation: runs the Rules (`rule()` in `rules.star`) of every Domain, then
//!   those of each Module and of the Modules in its depends, collecting every
//!   error of a stage;
//! - Generation: runs each validated Module's `generator()` (`module.star`),
//!   which returns the files to render.
//!
//! A Rule and a generator get only the kinds of objects they declare in `reads`.
//! Domains and Module Generators may `load("//domains/<path>.star", ...)`: shared
//! Starlark of the Domains (e.g. their defaults, or the network model), evaluated
//! once; `load(":<file>.star", ...)`, a file next to the loading one; and Module
//! Generators `load("@<Module>", ...)` from their depends. A Config Source or
//! Network Description loading a file of `domains/` by its path (e.g.
//! `network.star`) gets that same module.

use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::rc::Rc;

use anyhow::{anyhow, bail, Context, Result};
use starlark::any::ProvidesStaticType;
use starlark::environment::{FrozenModule, Globals, GlobalsBuilder, LibraryExtension, Module};
use starlark::eval::{Evaluator, FileLoader};
use starlark::starlark_module;
use starlark::syntax::{AstModule, Dialect};
use starlark::values::dict::DictRef;
use starlark::values::list::{AllocList, ListRef};
use starlark::values::none::NoneType;
use starlark::values::structs::AllocStruct;
use starlark::values::tuple::{AllocTuple, TupleRef};
use starlark::values::{FrozenValue, Heap, OwnedFrozenValue, Value};

/// What kind of file is being evaluated; Domains can restrict built-ins to a role.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Role {
    Target,
    Config,
    Test,
}

impl Role {
    fn name(self) -> &'static str {
        match self {
            Role::Target => "target",
            Role::Config => "config",
            Role::Test => "test",
        }
    }
}

/// What the engine is doing, which decides what `error()` does.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Phase {
    /// Evaluating files: `error()` stops at the call.
    Evaluate,
    /// Running Rules: `error()` records the error and the Rule goes on.
    Validate,
    /// Running a Module Generator: `error()` is refused.
    Generate,
}

/// An object declared through a Domain built-in.
#[derive(Debug, Clone)]
struct Object {
    kind: String,
    fields: serde_json::Map<String, serde_json::Value>,
}

/// A Module the Application uses: its folder and the Modules its generator may `load()`.
#[derive(Debug, Clone)]
pub struct ModuleInfo {
    pub name: String,
    pub dir: PathBuf,
    pub depends: Vec<String>,
}

impl ModuleInfo {
    /// Reads `<dir>/module.toml`.
    pub fn read(dir: &Path) -> Result<Self> {
        #[derive(serde::Deserialize)]
        struct Manifest {
            module: Section,
        }
        #[derive(serde::Deserialize)]
        struct Section {
            name: String,
            #[serde(default)]
            depends: Vec<String>,
        }
        let path = dir.join("module.toml");
        let text = std::fs::read_to_string(&path).with_context(|| format!("reading {}", path.display()))?;
        let m: Manifest = toml::from_str(&text).with_context(|| format!("parsing {}", path.display()))?;
        Ok(Self { name: m.module.name, dir: dir.to_path_buf(), depends: m.module.depends })
    }

    pub fn generator_file(&self) -> PathBuf {
        self.dir.join("generator").join("module.star")
    }

    pub fn rules_file(&self) -> PathBuf {
        self.dir.join("generator").join("rules.star")
    }

    pub fn templates_dir(&self) -> PathBuf {
        self.dir.join("generator").join("templates")
    }
}

/// One file a Module Generator asks for: template and its context.
#[derive(Debug)]
pub struct FileRequest {
    pub template: String,
    pub context: serde_json::Value,
}

/// A Rule (adr/0012): a named condition on the objects of the kinds it reads.
#[derive(Clone)]
pub struct Rule {
    /// The Domain (`os`) or Module (`Os`) that declares it.
    pub owner: String,
    pub name: String,
    pub reads: Vec<String>,
    pub autosar: Vec<String>,
    check: OwnedFrozenValue,
    file: PathBuf,
}

impl Rule {
    /// `<owner>/<name>`, as errors and listings show it.
    pub fn label(&self) -> String {
        format!("{}/{}", self.owner, self.name)
    }
}

/// What a Module Generator's `generator()` declares.
struct Generator {
    reads: Vec<String>,
    generate: OwnedFrozenValue,
}

/// One error found by Validation.
#[derive(Debug, Clone)]
struct Failure {
    location: String,
    message: String,
    rule: String,
}

impl Failure {
    fn text(&self) -> String {
        format!("{}: {} [{}]", self.location, self.message, self.rule)
    }

    /// Sorts by file, then line number, then the rest.
    fn key(&self) -> (String, u64, String) {
        let mut parts = self.location.splitn(3, ':');
        let file = parts.next().unwrap_or_default().to_string();
        let line = parts.next().and_then(|l| l.parse().ok()).unwrap_or(0);
        (file, line, self.text())
    }
}

/// Everything the Starlark natives need, reachable through `Evaluator::extra`.
#[derive(ProvidesStaticType)]
pub struct Engine {
    lib_globals: Globals,
    user_globals: Globals,
    test_globals: Globals,
    domains_root: PathBuf,
    domains: Vec<(String, FrozenModule)>,
    domain_rules: Vec<Rule>,
    /// Files loaded through `//domains/...` or `:<file>`, evaluated once.
    lib_cache: RefCell<HashMap<PathBuf, FrozenModule>>,
    /// Files being loaded: a load cycle is an error.
    loading: RefCell<HashSet<PathBuf>>,
    /// Domain and Module Generator files being evaluated, innermost last.
    evaluating: RefCell<Vec<PathBuf>>,
    /// Config Source files being evaluated (a Config Source, the network files
    /// it loads): a load cycle among them is an error, not a stack overflow.
    user_loading: RefCell<HashSet<PathBuf>>,
    /// Files of Domains and Module Generators: never the "where" of a declaration.
    library_files: RefCell<HashSet<String>>,
    modules: BTreeMap<String, ModuleInfo>,
    generators: RefCell<HashMap<String, Rc<Generator>>>,
    module_rules: RefCell<HashMap<String, Rc<Vec<Rule>>>>,
    objects: RefCell<Vec<Object>>,
    /// First error reported through `error()`, printed instead of a Starlark traceback.
    reported: RefCell<Option<String>>,
    phase: Cell<Phase>,
    /// The Rule running (its label), or the Module generating.
    running: RefCell<Option<String>>,
    /// Errors of the Validation stage running, or of the last one that failed.
    failures: RefCell<Vec<Failure>>,
    /// Modules whose Validation passed since the objects last changed.
    validated: RefCell<HashSet<String>>,
    /// Rules a test made fail on purpose (`assert_fails`).
    covered: RefCell<BTreeSet<String>>,
    /// In a test, what `modules()` returns instead of the Modules of the run.
    test_modules: RefCell<Option<Vec<String>>>,
    role: Cell<Role>,
    /// The file run for each role: where an error is located when no Config Source
    /// frame is on the call stack (inside a Rule or a Module Generator).
    sources: RefCell<HashMap<Role, String>>,
    /// The Application is a Module Test (adr/0010): no bus, no Target drivers.
    module_test: Cell<bool>,
}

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
fn strings(value: Value, what: &str) -> Result<Vec<String>> {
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
fn lib_natives(builder: &mut GlobalsBuilder) {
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
fn test_natives(builder: &mut GlobalsBuilder) {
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

fn dialect() -> Dialect {
    Dialect { enable_load: true, ..Dialect::Extended }
}

fn parse(path: &Path) -> Result<AstModule> {
    let text = std::fs::read_to_string(path).with_context(|| format!("reading {}", path.display()))?;
    AstModule::parse(&path.display().to_string(), text, &dialect()).map_err(|e| anyhow!("{e}"))
}

/// `load()` for Target Descriptions, Config Sources and test files: other such files
/// (e.g. a Network Description, or a helper the tests share), relative to the
/// loading file's directory. A file under `domains/` (e.g. the network model a
/// Network Description loads) is the one Domains and Module Generators load,
/// evaluated once.
struct UserLoader<'a> {
    engine: &'a Engine,
    dir: PathBuf,
}

impl FileLoader for UserLoader<'_> {
    fn load(&self, path: &str) -> starlark::Result<FrozenModule> {
        if path.starts_with('@') {
            return Err(starlark::Error::new_other(anyhow!("a Config Source cannot load a Module Generator ({path})")));
        }
        let file = self.dir.join(path);
        let result = match self.engine.under_domains(&file) {
            Some(relative) => self.engine.domain_library(&relative),
            None => self.engine.eval_user_file(&file),
        };
        result.map_err(starlark::Error::new_other)
    }
}

/// `load()` for Domains and Module Generators: `//domains/<path>.star` for every
/// library file, `:<file>.star` next to the loading file, and `@<Module>` for a
/// Module Generator, limited to its depends.
struct LibLoader<'a> {
    engine: &'a Engine,
    /// The Module Generator being evaluated; None for a Domain file.
    module: Option<String>,
    /// The directory of the loading file.
    dir: PathBuf,
}

impl LibLoader<'_> {
    fn who(&self) -> String {
        self.module.as_ref().map_or_else(|| "a Domain".into(), |m| format!("Module Generator {m}"))
    }
}

impl FileLoader for LibLoader<'_> {
    fn load(&self, path: &str) -> starlark::Result<FrozenModule> {
        let load = || -> Result<FrozenModule> {
            if let Some(relative) = path.strip_prefix("//domains/") {
                return self
                    .engine
                    .domain_library(relative)
                    .map_err(|e| anyhow!("{}: load(\"{path}\"): {e:#}", self.who()));
            }
            if let Some(name) = path.strip_prefix(':') {
                return self
                    .engine
                    .sibling_library(&self.dir, name, self.module.as_deref())
                    .map_err(|e| anyhow!("{}: load(\"{path}\"): {e:#}", self.who()));
            }
            let (Some(name), Some(me)) = (path.strip_prefix('@'), self.module.as_ref()) else {
                bail!(
                    "{}: load(\"{path}\"): only \"//domains/<path>.star\", \":<file>.star\"{} can be loaded",
                    self.who(),
                    if self.module.is_some() { " and \"@<Module>\"" } else { "" }
                );
            };
            if !self.engine.modules[me].depends.iter().any(|d| d == name) {
                bail!("Module Generator {me}: cannot load @{name}: not in `depends` of its module.toml");
            }
            self.engine.module_generator(name)
        };
        load().map_err(starlark::Error::new_other)
    }
}

/// The Rules declared by a frozen `rules.star`, in declaration order.
fn rules_of(frozen: &FrozenModule, owner: &str, file: &Path) -> Result<Vec<Rule>> {
    let Some(list) = frozen.owned_extra_value() else {
        return Ok(Vec::new());
    };
    let entries =
        ListRef::from_value(list.value()).ok_or_else(|| anyhow!("{}: unexpected declarations", file.display()))?;
    let mut rules: Vec<Rule> = Vec::new();
    for (i, entry) in entries.iter().enumerate() {
        let fields = TupleRef::from_value(entry).expect("entries are tuples");
        let [_, name, reads, autosar, _] = fields.content() else {
            bail!("{}: unexpected declaration", file.display());
        };
        let name = name.unpack_str().expect("checked by rule()").to_string();
        if rules.iter().any(|r| r.name == name) {
            bail!("{}: rule `{name}` declared twice", file.display());
        }
        let check = list.map(|l| {
            let entry = ListRef::from_value(l.to_value()).expect("a list")[i];
            let fields = TupleRef::from_value(entry).expect("a tuple");
            fields.content()[4].unpack_frozen().expect("frozen with its module")
        });
        rules.push(Rule {
            owner: owner.to_string(),
            name,
            reads: strings(*reads, "reads")?,
            autosar: strings(*autosar, "autosar")?,
            check,
            file: file.to_path_buf(),
        });
    }
    Ok(rules)
}

/// The `generator()` a frozen `module.star` declares.
fn generator_of(frozen: &FrozenModule, module: &str) -> Result<Generator> {
    let missing =
        || anyhow!("Module Generator {module}: its module.star does not call generator(reads = ..., generate = ...)");
    let list = frozen.owned_extra_value().ok_or_else(missing)?;
    let field = |i: usize| -> FrozenValue {
        let entry = ListRef::from_value(list.value()).expect("a list")[0];
        TupleRef::from_value(entry).expect("a tuple").content()[i].unpack_frozen().expect("frozen")
    };
    let reads = strings(field(1).to_value(), "reads")?;
    let generate = list.map(|_| field(2));
    Ok(Generator { reads, generate })
}

impl Engine {
    /// Loads every Domain under `domains_root` (sorted by name), their Rules, and
    /// the given Modules.
    pub fn new(domains_root: &Path, modules: Vec<ModuleInfo>) -> Result<Self> {
        let mut by_name = BTreeMap::new();
        for m in modules {
            if let Some(other) = by_name.get(&m.name).map(|o: &ModuleInfo| o.dir.clone()) {
                bail!("Module {} is declared twice: {} and {}", m.name, other.display(), m.dir.display());
            }
            by_name.insert(m.name.clone(), m);
        }
        let lib_globals = GlobalsBuilder::extended_by(&[LibraryExtension::StructType, LibraryExtension::Typing])
            .with(lib_natives)
            .build();
        let user_globals = GlobalsBuilder::extended_by(&[LibraryExtension::StructType]).build();
        let test_globals = GlobalsBuilder::extended_by(&[LibraryExtension::StructType]).with(test_natives).build();
        let mut engine = Engine {
            lib_globals,
            user_globals,
            test_globals,
            domains_root: domains_root.to_path_buf(),
            domains: Vec::new(),
            domain_rules: Vec::new(),
            lib_cache: RefCell::default(),
            loading: RefCell::default(),
            evaluating: RefCell::default(),
            user_loading: RefCell::default(),
            library_files: RefCell::default(),
            modules: by_name,
            generators: RefCell::default(),
            module_rules: RefCell::default(),
            objects: RefCell::default(),
            reported: RefCell::default(),
            phase: Cell::new(Phase::Evaluate),
            running: RefCell::default(),
            failures: RefCell::default(),
            validated: RefCell::default(),
            covered: RefCell::default(),
            test_modules: RefCell::default(),
            role: Cell::new(Role::Config),
            sources: RefCell::default(),
            module_test: Cell::new(false),
        };
        let mut dirs: Vec<PathBuf> = std::fs::read_dir(domains_root)
            .with_context(|| format!("reading {}", domains_root.display()))?
            .filter_map(|e| e.ok().map(|e| e.path()))
            .filter(|p| p.join("domain.star").is_file())
            .collect();
        dirs.sort();
        for dir in dirs {
            let name = dir.file_name().expect("domain dir has a name").to_string_lossy().into_owned();
            let frozen = engine.domain_library(&format!("{name}/domain.star"))?;
            if frozen.get_any_visibility("_check").is_ok() {
                bail!("Domain {name} defines _check: its conditions are Rules, in {name}/rules.star (adr/0012)");
            }
            engine.domains.push((name.clone(), frozen));
            let rules_file = dir.join("rules.star");
            if rules_file.is_file() {
                let frozen = engine.domain_library(&format!("{name}/rules.star"))?;
                engine.domain_rules.extend(rules_of(&frozen, &name, &rules_file)?);
            }
        }
        Ok(engine)
    }

    /// The file `domains/<relative>` (a Domain, or Starlark it shares), evaluated once.
    fn domain_library(&self, relative: &str) -> Result<FrozenModule> {
        let relative = Path::new(relative);
        let plain = relative.components().all(|c| matches!(c, std::path::Component::Normal(_)));
        if !plain || relative.extension().is_none_or(|e| e != "star") {
            bail!("{} is not a .star file under domains/", relative.display());
        }
        self.library(&self.domains_root.join(relative), None)
    }

    /// The file `name` in `dir` (`load(":<name>")`), evaluated once.
    fn sibling_library(&self, dir: &Path, name: &str, module: Option<&str>) -> Result<FrozenModule> {
        let file = Path::new(name);
        let plain =
            file.components().count() == 1 && matches!(file.components().next(), Some(std::path::Component::Normal(_)));
        if !plain || file.extension().is_none_or(|e| e != "star") {
            bail!("{name} is not a .star file next to the loading one");
        }
        self.library(&dir.join(file), module)
    }

    /// A library file, evaluated once; a load cycle is an error.
    fn library(&self, path: &Path, module: Option<&str>) -> Result<FrozenModule> {
        if let Some(m) = self.lib_cache.borrow().get(path) {
            return Ok(m.clone());
        }
        if !self.loading.borrow_mut().insert(path.to_path_buf()) {
            bail!("load cycle through {}", path.display());
        }
        let frozen = self.eval_lib_file(path, module);
        self.loading.borrow_mut().remove(path);
        let frozen = frozen?;
        self.lib_cache.borrow_mut().insert(path.to_path_buf(), frozen.clone());
        Ok(frozen)
    }

    /// `file`'s path relative to `domains/`, when it is an existing `.star` file there.
    fn under_domains(&self, file: &Path) -> Option<String> {
        let file = file.canonicalize().ok().filter(|f| f.extension().is_some_and(|e| e == "star"))?;
        let root = self.domains_root.canonicalize().ok()?;
        file.strip_prefix(root).ok().map(|r| r.to_string_lossy().into_owned())
    }

    /// Evaluates a Domain or Module Generator file into a frozen module.
    fn eval_lib_file(&self, path: &Path, module: Option<&str>) -> Result<FrozenModule> {
        let ast = parse(path)?;
        self.library_files.borrow_mut().insert(path.display().to_string());
        let dir = path.parent().map(Path::to_path_buf).unwrap_or_default();
        let loader = LibLoader { engine: self, module: module.map(str::to_string), dir };
        self.evaluating.borrow_mut().push(path.to_path_buf());
        let result = Module::with_temp_heap(|env| -> Result<FrozenModule> {
            {
                let mut eval = Evaluator::new(&env);
                eval.extra = Some(self);
                eval.set_loader(&loader);
                eval.eval_module(ast, &self.lib_globals).map_err(|e| self.error(&e))?;
            }
            env.freeze().map_err(|e| anyhow!("{e:?}"))
        });
        self.evaluating.borrow_mut().pop();
        result
    }

    /// The frozen Module Generator of `name`, evaluated once (also when a file
    /// next to it loads it as `:module.star`).
    fn module_generator(&self, name: &str) -> Result<FrozenModule> {
        let info = self.modules.get(name).ok_or_else(|| anyhow!("Module {name} is not used by this Application"))?;
        self.library(&info.generator_file(), Some(name))
    }

    /// What the Module Generator of `name` declares with `generator()`.
    fn generator(&self, name: &str) -> Result<Rc<Generator>> {
        if let Some(g) = self.generators.borrow().get(name) {
            return Ok(g.clone());
        }
        let generator = Rc::new(generator_of(&self.module_generator(name)?, name)?);
        self.generators.borrow_mut().insert(name.to_string(), generator.clone());
        Ok(generator)
    }

    /// The Rules of Module `name` (its `generator/rules.star`, if any).
    fn rules_of_module(&self, name: &str) -> Result<Rc<Vec<Rule>>> {
        if let Some(r) = self.module_rules.borrow().get(name) {
            return Ok(r.clone());
        }
        let info = self.modules.get(name).ok_or_else(|| anyhow!("Module {name} is not used by this Application"))?;
        let file = info.rules_file();
        let rules = if file.is_file() {
            let frozen = self.library(&file, Some(name))?;
            rules_of(&frozen, name, &file)?
        } else {
            Vec::new()
        };
        let rules = Rc::new(rules);
        self.module_rules.borrow_mut().insert(name.to_string(), rules.clone());
        Ok(rules)
    }

    /// Every Rule: the Domains', then each Module's, by Module name.
    pub fn rules(&self) -> Result<Vec<Rule>> {
        let mut all = self.domain_rules.clone();
        for name in self.modules.keys() {
            all.extend(self.rules_of_module(name)?.iter().cloned());
        }
        Ok(all)
    }

    /// A Starlark error, or the clean message reported through `error()`.
    fn error(&self, e: &starlark::Error) -> anyhow::Error {
        match self.reported.borrow().as_ref() {
            Some(message) => anyhow!("{message}"),
            None => anyhow!("{e}"),
        }
    }

    fn with_domain_builtins(&self, env: &Module) {
        for (_, domain) in &self.domains {
            env.import_public_symbols(domain);
        }
    }

    /// Evaluates a Target Description, a Config Source, or a file one of them or a
    /// test loads (e.g. a Network Description).
    fn eval_user_file(&self, path: &Path) -> Result<FrozenModule> {
        let key = std::fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
        if !self.user_loading.borrow_mut().insert(key.clone()) {
            bail!("load cycle through {}", path.display());
        }
        let result = self.eval_user_file_once(path);
        self.user_loading.borrow_mut().remove(&key);
        result
    }

    fn eval_user_file_once(&self, path: &Path) -> Result<FrozenModule> {
        let ast = parse(path)?;
        let dir = path.parent().map(Path::to_path_buf).unwrap_or_default();
        let loader = UserLoader { engine: self, dir };
        Module::with_temp_heap(|env| -> Result<FrozenModule> {
            self.with_domain_builtins(&env);
            {
                let mut eval = Evaluator::new(&env);
                eval.extra = Some(self);
                eval.set_loader(&loader);
                eval.eval_module(ast, &self.user_globals).map_err(|e| self.error(&e))?;
            }
            env.freeze().map_err(|e| anyhow!("{e:?}"))
        })
    }

    /// Marks the Application as a Module Test (`module_test()` in Starlark); the
    /// Modules validated before must be validated again.
    pub fn set_module_test(&self, value: bool) {
        self.module_test.set(value);
        self.validated.borrow_mut().clear();
    }

    /// The Modules of this run, sorted by name.
    pub fn modules(&self) -> impl Iterator<Item = &ModuleInfo> {
        self.modules.values()
    }

    /// Runs a Target Description (role `target`) or a Config Source (role `config`).
    pub fn run_file(&self, path: &Path, role: Role) -> Result<()> {
        self.role.set(role);
        self.sources.borrow_mut().insert(role, path.display().to_string());
        self.eval_user_file(path).map(|_| ())
    }

    /// The objects of the kinds in `reads`, as a Starlark struct: kind -> list of
    /// structs, in declaration order. Any other kind is not there.
    fn objects_value<'v>(&self, heap: Heap<'v>, reads: &[String]) -> Value<'v> {
        let mut by_kind: BTreeMap<&str, Vec<Value<'v>>> = reads.iter().map(|k| (k.as_str(), Vec::new())).collect();
        for o in self.objects.borrow().iter() {
            if let Some(list) = by_kind.get_mut(o.kind.as_str()) {
                let fields: Vec<(String, Value<'v>)> =
                    o.fields.iter().map(|(k, v)| (k.clone(), heap.alloc(v.clone()))).collect();
                list.push(heap.alloc(AllocStruct(fields)));
            }
        }
        heap.alloc(AllocStruct(by_kind.into_iter().map(|(k, v)| (k.to_string(), heap.alloc(v)))))
    }

    /// Calls `function(objects)` from a frozen module, in an evaluator of its own,
    /// with the objects of the kinds in `reads`, and returns the result as plain data.
    fn call_with_objects(&self, function: &OwnedFrozenValue, reads: &[String]) -> Result<serde_json::Value> {
        Module::with_temp_heap(|env| {
            // SAFETY: the value is kept alive by `env`'s frozen heap (add_reference),
            // and `env` outlives every use of it below. The safe `owned_value` cannot
            // be used here: it ties the value to a borrow of `env`, while
            // `Evaluator::new(&env)` needs it for the whole lifetime of `env`'s heap.
            let function = unsafe { function.owned_frozen_value(env.frozen_heap()) }.to_value();
            let objects = self.objects_value(env.heap(), reads);
            let mut eval = Evaluator::new(&env);
            eval.extra = Some(self);
            let result = eval.eval_function(function, &[objects], &[]).map_err(|e| self.error(&e))?;
            result.to_json_value()
        })
    }

    /// Runs `rules`, collecting every error; fails with all of them, sorted by location.
    fn run_stage<'a>(&self, rules: impl IntoIterator<Item = &'a Rule>) -> Result<()> {
        self.failures.borrow_mut().clear();
        for rule in rules {
            let before = self.failures.borrow().len();
            *self.running.borrow_mut() = Some(rule.label());
            let result = self.call_with_objects(&rule.check, &rule.reads);
            // A Rule that reported an error may stumble on what it reported: only
            // a Rule that fails without reporting anything is broken.
            if let Err(e) = result {
                if self.failures.borrow().len() == before {
                    self.failures.borrow_mut().push(Failure {
                        location: rule.file.display().to_string(),
                        message: format!("the Rule failed (it reads {}): {e:#}", rule.reads.join(", ")),
                        rule: rule.label(),
                    });
                }
            }
        }
        *self.running.borrow_mut() = None;
        let mut failures = self.failures.borrow().clone();
        if failures.is_empty() {
            return Ok(());
        }
        failures.sort_by_key(Failure::key);
        let text = failures.iter().map(Failure::text).collect::<Vec<_>>().join("\n");
        *self.reported.borrow_mut() = Some(text.clone());
        Err(anyhow!(text))
    }

    /// Validation of `modules`: every Domain Rule, then (if they all passed) the
    /// Rules of each of them and of the Modules in their depends.
    fn validate_modules(&self, modules: &[String]) -> Result<()> {
        let mut closure = BTreeSet::new();
        let mut todo: Vec<String> = modules.to_vec();
        while let Some(name) = todo.pop() {
            let info =
                self.modules.get(&name).ok_or_else(|| anyhow!("Module {name} is not used by this Application"))?;
            if closure.insert(name.clone()) {
                todo.extend(info.depends.iter().filter(|d| self.modules.contains_key(*d)).cloned());
            }
        }
        let mut module_rules = Vec::new();
        for name in &closure {
            module_rules.push(self.rules_of_module(name)?);
        }
        self.phase.set(Phase::Validate);
        let result = self
            .run_stage(&self.domain_rules)
            .and_then(|()| self.run_stage(module_rules.iter().flat_map(|r| r.iter())));
        self.phase.set(Phase::Evaluate);
        result?;
        self.validated.borrow_mut().extend(closure);
        Ok(())
    }

    /// Validation of every Module of the run (adr/0012).
    pub fn validate(&self) -> Result<()> {
        let all: Vec<String> = self.modules.keys().cloned().collect();
        self.validate_modules(&all)
    }

    /// What the Module Generator of `module` returns; refused unless its
    /// Validation passed since the objects last changed.
    fn call_generate(&self, module: &str) -> Result<serde_json::Value> {
        let generator = self.generator(module)?;
        if !self.validated.borrow().contains(module) {
            bail!("Module Generator {module}: not run, the Module has not passed Validation (adr/0012)");
        }
        self.phase.set(Phase::Generate);
        *self.running.borrow_mut() = Some(module.to_string());
        let result = self.call_with_objects(&generator.generate, &generator.reads);
        *self.running.borrow_mut() = None;
        self.phase.set(Phase::Evaluate);
        result
    }

    /// Asks every Module Generator for its files; each Module must have passed
    /// Validation (`validate()`).
    pub fn generate(&self) -> Result<BTreeMap<String, BTreeMap<String, FileRequest>>> {
        let mut all = BTreeMap::new();
        for name in self.modules.keys() {
            all.insert(name.clone(), parse_files(name, self.call_generate(name)?)?);
        }
        Ok(all)
    }

    /// The Rules (labels) tests made fail with `assert_fails`.
    pub fn covered(&self) -> BTreeSet<String> {
        self.covered.borrow().clone()
    }

    /// Runs every `test_*` function of a test file, each with no declared objects.
    /// Returns the names of the tests that ran.
    pub fn run_test_file(&self, path: &Path) -> Result<Vec<String>> {
        let ast = parse(path)?;
        let dir = path.parent().map(Path::to_path_buf).unwrap_or_default();
        let loader = UserLoader { engine: self, dir };
        self.role.set(Role::Test);
        self.sources.borrow_mut().insert(Role::Test, path.display().to_string());
        Module::with_temp_heap(|env| -> Result<Vec<String>> {
            self.with_domain_builtins(&env);
            let mut eval = Evaluator::new(&env);
            eval.extra = Some(self);
            eval.set_loader(&loader);
            eval.eval_module(ast, &self.test_globals).map_err(|e| self.error(&e))?;
            let mut names: Vec<String> =
                env.names().map(|n| n.as_str().to_string()).filter(|n| n.starts_with("test_")).collect();
            names.sort();
            for name in &names {
                self.objects.borrow_mut().clear();
                self.validated.borrow_mut().clear();
                self.module_test.set(false);
                self.test_modules.borrow_mut().take();
                self.reported.borrow_mut().take();
                let test = env.get(name).expect("listed name exists");
                eval.eval_function(test, &[], &[])
                    .map_err(|e| self.error(&e))
                    .with_context(|| format!("{}: {name}", path.display()))?;
            }
            Ok(names)
        })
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

/// `generate()` returns {file name: (template, context)}.
fn parse_files(module: &str, value: serde_json::Value) -> Result<BTreeMap<String, FileRequest>> {
    let serde_json::Value::Object(map) = value else {
        bail!("Module Generator {module}: generate() must return a dict of file name -> (template, context)");
    };
    map.into_iter()
        .map(|(file, request)| match request {
            serde_json::Value::Array(mut pair) if pair.len() == 2 => {
                let context = pair.pop().expect("two elements");
                let Some(template) = pair.pop().and_then(|t| t.as_str().map(str::to_string)) else {
                    bail!("Module Generator {module}: {file}: template name must be a string");
                };
                Ok((file, FileRequest { template, context }))
            }
            _ => bail!("Module Generator {module}: {file}: expected (template, context)"),
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TempDir;

    /// A Domain with a `thing(name, n)` built-in whose Rule refuses n < 0, and a
    /// Module `M` whose Rule refuses a thing named `fail` and whose generator
    /// renders one file.
    fn world(dir: &TempDir) -> Engine {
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

rule(name = "n-not-negative", reads = ["thing"], check = _not_negative)
"#,
        );
        dir.write("modules/M/module.toml", "[module]\nname = \"M\"\n");
        dir.write(
            "modules/M/generator/rules.star",
            r#"
def _no_fail(objects):
    for t in objects.thing:
        if t.name == "fail":
            error(None, "M cannot generate `fail`")

rule(name = "no-fail", reads = ["thing"], check = _no_fail, autosar = ["SWS_M_00001"])
"#,
        );
        dir.write(
            "modules/M/generator/module.star",
            r#"
def _generate(objects):
    things = objects.thing
    return {"M_Cfg.h": ("M_Cfg.h.j2", {"count": len(things), "big": hex(things[0].n) if things else ""})}

generator(reads = ["thing"], generate = _generate)
"#,
        );
        let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
        Engine::new(&dir.path().join("domains"), vec![module]).expect("engine")
    }

    fn error_of<T>(result: Result<T>) -> String {
        match result {
            Ok(_) => panic!("expected an error"),
            Err(e) => format!("{e:#}"),
        }
    }

    #[test]
    fn objects_are_located_at_the_config_source_line_not_the_domain() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "\nthing(name = \"a\", n = -1)\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        let message = error_of(engine.validate());
        assert!(message.starts_with(&format!("{}:2:", config.display())), "{message}");
        assert!(message.contains("thing `a`: n must not be negative [things/n-not-negative]"), "{message}");
    }

    #[test]
    fn errors_of_a_module_rule_fall_back_to_the_config_source() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "thing(name = \"fail\")\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        let message = error_of(engine.validate());
        assert_eq!(message, format!("{}: M cannot generate `fail` [M/no-fail]", config.display()));
    }

    #[test]
    fn validation_reports_every_error_of_a_stage_sorted_by_line() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "thing(name = \"b\", n = -2)\nthing(name = \"a\", n = -1)\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        let message = error_of(engine.validate());
        let lines: Vec<&str> = message.lines().collect();
        assert_eq!(lines.len(), 2, "{message}");
        assert!(lines[0].contains(":1:") && lines[0].contains("thing `b`"), "{message}");
        assert!(lines[1].contains(":2:") && lines[1].contains("thing `a`"), "{message}");
    }

    #[test]
    fn module_rules_run_only_after_the_domain_rules_passed() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "thing(name = \"fail\", n = -1)\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        let message = error_of(engine.validate());
        assert!(message.contains("[things/n-not-negative]"), "{message}");
        assert!(!message.contains("[M/no-fail]"), "{message}");
    }

    #[test]
    fn generation_is_refused_without_validation() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "thing(name = \"a\")\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        let message = error_of(engine.generate());
        assert!(message.contains("Module Generator M: not run, the Module has not passed Validation"), "{message}");
        engine.validate().expect("valid");
        assert_eq!(engine.generate().expect("generates")["M"]["M_Cfg.h"].context["count"], 1);
    }

    #[test]
    fn error_is_refused_during_generation() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "def thing():\n    declare(\"thing\")\n");
        dir.write("modules/M/module.toml", "[module]\nname = \"M\"\n");
        dir.write(
            "modules/M/generator/module.star",
            "def _g(objects):\n    error(None, \"too late\")\n\ngenerator(reads = [], generate = _g)\n",
        );
        let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
        let engine = Engine::new(&dir.path().join("domains"), vec![module]).expect("engine");
        engine.validate().expect("valid");
        let message = error_of(engine.generate());
        assert!(message.contains("too late\nModule Generator M reported this during Generation"), "{message}");
    }

    #[test]
    fn a_rule_sees_only_the_kinds_it_reads() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "def a():\n    declare(\"a\")\n\ndef b():\n    declare(\"b\")\n");
        dir.write(
            "domains/d/rules.star",
            "def _peek(objects):\n    return len(objects.b)\n\nrule(name = \"peek\", reads = [\"a\"], check = _peek)\n",
        );
        let engine = Engine::new(&dir.path().join("domains"), vec![]).expect("engine");
        let config = dir.write("config.star", "a()\nb()\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        let message = error_of(engine.validate());
        assert!(message.contains("the Rule failed (it reads a)"), "{message}");
        assert!(message.contains("[d/peek]"), "{message}");
    }

    #[test]
    fn rules_and_generators_are_declared_in_their_own_files() {
        let cases = [
            ("domains/d/domain.star", "rule(name = \"x\", reads = [], check = lambda o: None)\n", "rule() belongs in a rules.star"),
            ("domains/d/rules.star", "rule(name = \"Bad_Name\", reads = [], check = lambda o: None)\n", "a name is lowercase letters"),
            ("domains/d/rules.star", "rule(name = \"x\", reads = \"a\", check = lambda o: None)\n", "reads must be a list of strings"),
            ("domains/d/rules.star", "rule(name = \"x\", reads = [], check = 1)\n", "check must be a function"),
            (
                "domains/d/rules.star",
                "rule(name = \"x\", reads = [], check = lambda o: None)\nrule(name = \"x\", reads = [], check = lambda o: None)\n",
                "rule `x` declared twice",
            ),
            ("domains/d/domain.star", "def _check(objects):\n    pass\n", "Domain d defines _check"),
        ];
        for (file, text, expected) in cases {
            let dir = TempDir::new();
            dir.write("domains/d/domain.star", "");
            dir.write(file, text);
            let message = error_of(Engine::new(&dir.path().join("domains"), vec![]));
            assert!(message.contains(expected), "{file}: {message}");
        }
    }

    #[test]
    fn a_module_star_must_call_generator_once() {
        for (text, expected) in [
            ("def generate(objects):\n    return {}\n", "does not call generator("),
            (
                "generator(reads = [], generate = lambda o: {})\ngenerator(reads = [], generate = lambda o: {})\n",
                "generator() called more than once",
            ),
        ] {
            let dir = TempDir::new();
            dir.write("domains/d/domain.star", "");
            dir.write("modules/M/module.toml", "[module]\nname = \"M\"\n");
            dir.write("modules/M/generator/module.star", text);
            let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
            let engine = Engine::new(&dir.path().join("domains"), vec![module]).expect("engine");
            engine.validate().expect("valid");
            let message = error_of(engine.generate());
            assert!(message.contains(expected), "{message}");
        }
    }

    #[test]
    fn rules_are_listed_with_their_owner_reads_and_autosar_references() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let rules = engine.rules().expect("rules");
        let listed: Vec<(String, Vec<String>, Vec<String>)> =
            rules.iter().map(|r| (r.label(), r.reads.clone(), r.autosar.clone())).collect();
        assert_eq!(
            listed,
            vec![
                ("things/n-not-negative".to_string(), vec!["thing".to_string()], vec![]),
                ("M/no-fail".to_string(), vec!["thing".to_string()], vec!["SWS_M_00001".to_string()]),
            ]
        );
    }

    #[test]
    fn hex_takes_64_bit_values() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "thing(name = \"a\", n = 0x18daf11012345678)\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        engine.validate().expect("valid");
        let files = engine.generate().expect("generates");
        assert_eq!(files["M"]["M_Cfg.h"].context["big"], "0x18daf11012345678");
    }

    #[test]
    fn hex_refuses_negatives_and_non_integers() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "def h(v):\n    return hex(v)\n");
        let engine = Engine::new(&dir.path().join("domains"), vec![]).expect("engine");
        for (value, shown) in [("-1", "-1"), ("\"16\"", "\"16\""), ("1.5", "1.5")] {
            let config = dir.write("config.star", &format!("h({value})\n"));
            let message = error_of(engine.run_file(&config, Role::Config));
            assert!(message.contains(&format!("hex() needs a non-negative integer, got {shown}")), "{message}");
        }
    }

    #[test]
    fn is_c_identifier_takes_letters_digits_and_underscores_not_starting_with_a_digit() {
        let dir = TempDir::new();
        dir.write(
            "domains/d/domain.star",
            "def check(name):\n    if not is_c_identifier(name):\n        fail(\"refused\")\n",
        );
        let engine = Engine::new(&dir.path().join("domains"), vec![]).expect("engine");
        let cases = [
            ("Door", true),
            ("_", true),
            ("_door_1", true),
            ("CAN0", true),
            ("", false),
            ("0door", false),
            ("door-1", false),
            ("door 1", false),
            ("door.1", false),
            ("d\u{e9}verrouill\u{e9}", false),
            ("\u{c9}cran", false),
            ("door\u{661}", false),
        ];
        for (name, expected) in cases {
            let config = dir.write("config.star", &format!("check({name:?})\n"));
            let taken = engine.run_file(&config, Role::Config).is_ok();
            assert_eq!(taken, expected, "is_c_identifier({name:?})");
        }
    }

    #[test]
    fn assert_fails_matches_the_error_not_the_source_line_that_raised_it() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "");
        let engine = Engine::new(&dir.path().join("domains"), vec![]).expect("engine");
        let run = |body: &str| engine.run_test_file(&dir.write("t.star", &format!("def test_it():\n    {body}\n")));
        run("assert_fails(lambda: fail(\"boom\"), \"boom\")").expect("the message of the error");
        run("assert_fails(lambda: fail(\"boom\"), \"t.star:2, in \")").expect("a location of the traceback");
        // "bang" is only in the quoted source line, not in the error.
        let message = error_of(run("assert_fails(lambda: fail(\"boom\"), \"bang\")"));
        assert!(message.contains("expected a failure containing \"bang\""), "{message}");
    }

    #[test]
    fn a_config_source_load_cycle_is_an_error() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "");
        let engine = Engine::new(&dir.path().join("domains"), vec![]).expect("engine");
        let a = dir.write("a.star", "load(\"b.star\", \"y\")\nx = 1\n");
        dir.write("b.star", "load(\"a.star\", \"x\")\ny = 2\n");
        let message = error_of(engine.run_file(&a, Role::Config));
        assert!(message.contains("load cycle through"), "{message}");
        assert!(message.contains("a.star"), "{message}");
        let me = dir.write("me.star", "load(\"me.star\", \"x\")\nx = 1\n");
        let message = error_of(engine.run_file(&me, Role::Config));
        assert!(message.contains("load cycle through"), "{message}");
    }

    #[test]
    fn a_module_generator_with_depends_loads_only_those() {
        // A has depends, but not B: the check looks for B among them.
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "");
        dir.write("modules/A/module.toml", "[module]\nname = \"A\"\ndepends = [\"C\"]\n");
        dir.write(
            "modules/A/generator/module.star",
            "load(\"@B\", \"x\")\ngenerator(reads = [], generate = lambda o: {})\n",
        );
        for m in ["B", "C"] {
            dir.write(&format!("modules/{m}/module.toml"), &format!("[module]\nname = \"{m}\"\n"));
            dir.write(
                &format!("modules/{m}/generator/module.star"),
                "x = 1\ngenerator(reads = [], generate = lambda o: {})\n",
            );
        }
        let modules =
            ["A", "B", "C"].map(|m| ModuleInfo::read(&dir.path().join("modules").join(m)).expect("module.toml"));
        let engine = Engine::new(&dir.path().join("domains"), modules.to_vec()).expect("engine");
        engine.validate().expect("valid");
        let message = error_of(engine.generate());
        assert!(message.contains("cannot load @B: not in `depends` of its module.toml"), "{message}");
    }

    #[test]
    fn a_module_generator_loads_only_its_depends() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "");
        dir.write("modules/A/module.toml", "[module]\nname = \"A\"\n");
        dir.write(
            "modules/A/generator/module.star",
            "load(\"@B\", \"x\")\ngenerator(reads = [], generate = lambda o: {})\n",
        );
        dir.write("modules/B/module.toml", "[module]\nname = \"B\"\n");
        dir.write("modules/B/generator/module.star", "x = 1\ngenerator(reads = [], generate = lambda o: {})\n");
        let modules = ["A", "B"].map(|m| ModuleInfo::read(&dir.path().join("modules").join(m)).expect("module.toml"));
        let engine = Engine::new(&dir.path().join("domains"), modules.to_vec()).expect("engine");
        engine.validate().expect("valid");
        let message = error_of(engine.generate());
        assert!(message.contains("cannot load @B: not in `depends` of its module.toml"), "{message}");
    }

    #[test]
    fn domains_and_module_generators_load_shared_starlark_from_domains() {
        let dir = TempDir::new();
        dir.write("domains/d/shared.star", "LIMIT = 3\ndef twice(n):\n    return 2 * n\n");
        dir.write(
            "domains/d/domain.star",
            "load(\"//domains/d/shared.star\", _LIMIT = \"LIMIT\")\ndef thing(n = _LIMIT):\n    declare(\"thing\", n = n)\n",
        );
        dir.write("modules/M/module.toml", "[module]\nname = \"M\"\n");
        dir.write(
            "modules/M/generator/module.star",
            "load(\"//domains/d/shared.star\", \"twice\")\ndef _g(objects):\n    return {\"a.h\": (\"a.h.j2\", {\"n\": twice(objects.thing[0].n)})}\ngenerator(reads = [\"thing\"], generate = _g)\n",
        );
        let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
        let engine = Engine::new(&dir.path().join("domains"), vec![module]).expect("engine");
        let config = dir.write("config.star", "thing()\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        engine.validate().expect("valid");
        assert_eq!(engine.generate().expect("generates")["M"]["a.h"].context["n"], 6);
        // Loaded under a private name, it is not a Config Source built-in.
        let config = dir.write("config2.star", "_LIMIT\n");
        let message = error_of(engine.run_file(&config, Role::Config));
        assert!(message.contains("Variable `_LIMIT` not found"), "{message}");
    }

    #[test]
    fn rules_and_module_generators_share_a_sibling_file() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "def thing(n):\n    declare(\"thing\", n = n)\n");
        dir.write("modules/M/module.toml", "[module]\nname = \"M\"\n");
        dir.write("modules/M/generator/limits.star", "MAX = 2\n");
        dir.write(
            "modules/M/generator/rules.star",
            "load(\":limits.star\", \"MAX\")\ndef _max(objects):\n    for t in objects.thing:\n        if t.n > MAX:\n            error(t, \"above %d\" % MAX)\nrule(name = \"max\", reads = [\"thing\"], check = _max)\n",
        );
        dir.write(
            "modules/M/generator/module.star",
            "load(\":limits.star\", \"MAX\")\ngenerator(reads = [], generate = lambda o: {\"a.h\": (\"a.h.j2\", {\"max\": MAX})})\n",
        );
        let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
        let engine = Engine::new(&dir.path().join("domains"), vec![module]).expect("engine");
        let config = dir.write("config.star", "thing(n = 3)\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        assert!(error_of(engine.validate()).contains("above 2 [M/max]"));
    }

    #[test]
    fn a_config_source_loading_a_file_of_domains_gets_the_one_evaluated_module() {
        let dir = TempDir::new();
        // The top-level declare() counts the evaluations of the shared file.
        dir.write("domains/d/shared.star", "declare(\"evaluated\")\nLIMIT = 3\n");
        dir.write("domains/d/domain.star", "load(\"//domains/d/shared.star\", _LIMIT = \"LIMIT\")\n");
        dir.write("modules/M/module.toml", "[module]\nname = \"M\"\n");
        dir.write(
            "modules/M/generator/module.star",
            "def _g(objects):\n    return {\"a.h\": (\"a.h.j2\", {\"n\": len(objects.evaluated)})}\n\ngenerator(reads = [\"evaluated\"], generate = _g)\n",
        );
        let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
        let engine = Engine::new(&dir.path().join("domains"), vec![module]).expect("engine");
        dir.write("networks/net.star", "load(\"../domains/d/shared.star\", \"LIMIT\")\nNET = LIMIT\n");
        let config = dir.write("apps/a/config.star", "load(\"../../networks/net.star\", \"NET\")\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        engine.validate().expect("valid");
        assert_eq!(engine.generate().expect("generates")["M"]["a.h"].context["n"], 1);
    }

    #[test]
    fn loads_outside_domains_and_cycles_are_refused() {
        let cases = [
            ("load(\"//domains/../x.star\", \"x\")", "is not a .star file under domains/"),
            ("load(\"//domains/d/a.txt\", \"x\")", "is not a .star file under domains/"),
            ("load(\":../x.star\", \"x\")", "is not a .star file next to the loading one"),
            ("load(\"other.star\", \"x\")", "only \"//domains/<path>.star\", \":<file>.star\" can be loaded"),
            ("load(\"@M\", \"x\")", "only \"//domains/<path>.star\", \":<file>.star\" can be loaded"),
            ("load(\"//domains/d/a.star\", \"x\")", "load cycle through"),
            ("load(\":a.star\", \"x\")", "load cycle through"),
        ];
        for (load, expected) in cases {
            let dir = TempDir::new();
            dir.write("domains/d/a.star", "load(\"//domains/d/b.star\", \"y\")\nx = y\n");
            dir.write("domains/d/b.star", "load(\"//domains/d/a.star\", \"x\")\ny = x\n");
            dir.write("domains/d/domain.star", &format!("{load}\n"));
            let message = error_of(Engine::new(&dir.path().join("domains"), vec![]));
            assert!(message.contains(expected), "{load}: {message}");
        }
    }

    #[test]
    fn two_modules_of_the_same_name_are_refused() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "");
        dir.write("one/module.toml", "[module]\nname = \"M\"\n");
        dir.write("two/module.toml", "[module]\nname = \"M\"\n");
        let modules = ["one", "two"].map(|d| ModuleInfo::read(&dir.path().join(d)).expect("module.toml"));
        let message = error_of(Engine::new(&dir.path().join("domains"), modules.to_vec()));
        assert!(message.starts_with("Module M is declared twice"), "{message}");
    }

    #[test]
    fn generate_results_must_be_files_of_template_and_context() {
        let cases = [
            (serde_json::json!([]), "generate() must return a dict"),
            (serde_json::json!({"a.h": "a.h.j2"}), "a.h: expected (template, context)"),
            (serde_json::json!({"a.h": [1, {}]}), "a.h: template name must be a string"),
        ];
        for (value, expected) in cases {
            let message = error_of(parse_files("M", value));
            assert!(message.contains(expected), "{message}");
        }
        let files = parse_files("M", serde_json::json!({"a.h": ["a.h.j2", {"x": 1}]})).expect("valid");
        assert_eq!(files["a.h"].template, "a.h.j2");
    }
}
