// SPDX-License-Identifier: Apache-2.0
//! The Starlark world of the Config Generator (adr/0005).
//!
//! The generator knows no Domain and no Module by name. It
//! - evaluates every Domain (`domains/<name>/domain.star`); their public functions
//!   become the built-ins of Target Descriptions and Config Sources;
//! - evaluates the Target Description and the Config Source, collecting the objects
//!   the built-ins `declare()`, each with the Config Source line that declared it;
//! - runs every Domain's `_check(objects)`;
//! - calls each Module Generator's `generate(objects)`
//!   (`modules/<Name>/generator/module.star`), which returns the files to render.
//!
//! Domains and Module Generators may `load("//domains/<path>.star", ...)`: shared
//! Starlark of the Domains (e.g. their defaults, or the network model), evaluated
//! once; a Config Source or Network Description loading such a file by its path
//! (e.g. `network.star`) gets that same module. Module Generators may also
//! `load("@<Module>", ...)` from their depends.

use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};

use anyhow::{anyhow, bail, Context, Result};
use starlark::any::ProvidesStaticType;
use starlark::environment::{FrozenModule, Globals, GlobalsBuilder, LibraryExtension, Module};
use starlark::eval::{Evaluator, FileLoader};
use starlark::starlark_module;
use starlark::syntax::{AstModule, Dialect};
use starlark::values::dict::DictRef;
use starlark::values::none::NoneType;
use starlark::values::structs::AllocStruct;
use starlark::values::{Heap, Value};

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

/// Everything the Starlark natives need, reachable through `Evaluator::extra`.
#[derive(ProvidesStaticType)]
pub struct Engine {
    lib_globals: Globals,
    user_globals: Globals,
    test_globals: Globals,
    domains_root: PathBuf,
    domains: Vec<(String, FrozenModule)>,
    /// Files loaded through `//domains/...`, evaluated once.
    lib_cache: RefCell<HashMap<PathBuf, FrozenModule>>,
    /// Files being loaded through `//domains/...`: a load cycle is an error.
    loading: RefCell<HashSet<PathBuf>>,
    /// Files of Domains and Module Generators: never the "where" of a declaration.
    library_files: RefCell<HashSet<String>>,
    modules: BTreeMap<String, ModuleInfo>,
    module_cache: RefCell<HashMap<String, FrozenModule>>,
    objects: RefCell<Vec<Object>>,
    /// First error reported through `error()`, printed instead of a Starlark traceback.
    reported: RefCell<Option<String>>,
    role: Cell<Role>,
    /// The file run for each role: where an error is located when no Config Source
    /// frame is on the call stack (inside `_check()` or `generate()`).
    sources: RefCell<HashMap<Role, String>>,
    /// The Application is a Module Test (adr/0010): no bus, no Target drivers.
    module_test: Cell<bool>,
}

fn engine<'a>(eval: &Evaluator<'_, 'a, '_>) -> &'a Engine {
    eval.extra.and_then(|e| e.downcast_ref::<Engine>()).expect("Starlark evaluated outside the Engine")
}

/// `file:line:col` of the innermost Config Source (or Target Description, or test)
/// frame on the call stack: where the user wrote the call. With none (the engine
/// called a Domain's `_check()` or a Module Generator's `generate()`), the file run
/// for the current role.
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
        engine(eval).objects.borrow_mut().push(Object { kind, fields: map });
        Ok(NoneType)
    }

    /// Stops generation with `message`, located at `at` (an object, or None for the
    /// current Config Source call).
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
        Err(report(eval, format!("{location}: {message}")))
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
        Ok(engine(eval).modules.keys().cloned().collect())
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

    /// Calls `fn` and expects it to fail with an error containing `message`.
    fn assert_fails<'v>(
        #[starlark(require = pos)] function: Value<'v>,
        #[starlark(require = pos)] message: String,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<NoneType> {
        let result = eval.eval_function(function, &[], &[]);
        let reported = engine(eval).reported.borrow_mut().take();
        match result {
            Ok(_) => bail!("expected a failure containing {message:?}, but it succeeded"),
            Err(e) => {
                let text = reported.unwrap_or_else(|| e.to_string());
                if !text.contains(&message) {
                    bail!("expected a failure containing {message:?}, got:\n{text}");
                }
            }
        }
        Ok(NoneType)
    }

    /// Makes the Application of this test a Module Test, or not (`module_test()`).
    #[allow(clippy::unnecessary_wraps)] // the form #[starlark_module] expects
    fn set_module_test(#[starlark(require = pos)] value: bool, eval: &mut Evaluator) -> anyhow::Result<NoneType> {
        engine(eval).module_test.set(value);
        Ok(NoneType)
    }

    /// Runs every Domain's checks on the objects declared so far.
    fn check(eval: &mut Evaluator) -> anyhow::Result<NoneType> {
        engine(eval).run_checks()?;
        Ok(NoneType)
    }

    /// Runs the checks, then the Module Generator of `module`; returns what its
    /// `generate()` returns (as plain data).
    fn generate<'v>(
        #[starlark(require = pos)] module: String,
        eval: &mut Evaluator<'v, '_, '_>,
    ) -> anyhow::Result<Value<'v>> {
        let engine = engine(eval);
        engine.run_checks()?;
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

/// `load()` for Config Sources: other Config Source files (e.g. a Network Description),
/// relative to the loading file's directory. A file under `domains/` (e.g. the network
/// model a Network Description loads) is the one Domains and Module Generators load,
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
/// library file, and `@<Module>` for a Module Generator, limited to its depends.
struct LibLoader<'a> {
    engine: &'a Engine,
    /// The Module Generator being evaluated; None for a Domain file.
    module: Option<String>,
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
            let (Some(name), Some(me)) = (path.strip_prefix('@'), self.module.as_ref()) else {
                bail!(
                    "{}: load(\"{path}\"): only \"//domains/<path>.star\"{} can be loaded",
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

impl Engine {
    /// Loads every Domain under `domains_root` (sorted by name) and the given Modules.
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
            lib_cache: RefCell::default(),
            loading: RefCell::default(),
            library_files: RefCell::default(),
            modules: by_name,
            module_cache: RefCell::default(),
            objects: RefCell::default(),
            reported: RefCell::default(),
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
            engine.domains.push((name, frozen));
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
        let path = self.domains_root.join(relative);
        if let Some(m) = self.lib_cache.borrow().get(&path) {
            return Ok(m.clone());
        }
        if !self.loading.borrow_mut().insert(path.clone()) {
            bail!("load cycle through {}", path.display());
        }
        let frozen = self.eval_lib_file(&path, None);
        self.loading.borrow_mut().remove(&path);
        let frozen = frozen?;
        self.lib_cache.borrow_mut().insert(path, frozen.clone());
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
        let loader = LibLoader { engine: self, module: module.map(str::to_string) };
        let module = Module::with_temp_heap(|env| -> Result<FrozenModule> {
            {
                let mut eval = Evaluator::new(&env);
                eval.extra = Some(self);
                eval.set_loader(&loader);
                eval.eval_module(ast, &self.lib_globals).map_err(|e| self.error(&e))?;
            }
            env.freeze().map_err(|e| anyhow!("{e:?}"))
        })?;
        Ok(module)
    }

    /// The frozen Module Generator of `name`, evaluated once.
    fn module_generator(&self, name: &str) -> Result<FrozenModule> {
        if let Some(m) = self.module_cache.borrow().get(name) {
            return Ok(m.clone());
        }
        let info = self.modules.get(name).ok_or_else(|| anyhow!("Module {name} is not used by this Application"))?;
        let frozen = self.eval_lib_file(&info.generator_file(), Some(name))?;
        self.module_cache.borrow_mut().insert(name.to_string(), frozen.clone());
        Ok(frozen)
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

    /// Evaluates a Target Description, Config Source or Network Description file.
    fn eval_user_file(&self, path: &Path) -> Result<FrozenModule> {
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

    /// Marks the Application as a Module Test (`module_test()` in Starlark).
    pub fn set_module_test(&self, value: bool) {
        self.module_test.set(value);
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

    /// Declared objects as a Starlark dict: kind -> list of structs, in declaration order.
    fn objects_value<'v>(&self, heap: Heap<'v>) -> Value<'v> {
        let mut by_kind: BTreeMap<String, Vec<Value<'v>>> = BTreeMap::new();
        for o in self.objects.borrow().iter() {
            let fields: Vec<(String, Value<'v>)> =
                o.fields.iter().map(|(k, v)| (k.clone(), heap.alloc(v.clone()))).collect();
            by_kind.entry(o.kind.clone()).or_default().push(heap.alloc(AllocStruct(fields)));
        }
        let dict: Vec<(String, Value<'v>)> = by_kind.into_iter().map(|(k, v)| (k, heap.alloc(v))).collect();
        heap.alloc(starlark::values::dict::AllocDict(dict))
    }

    /// Calls `function(objects)` from a frozen module, in an evaluator of its own,
    /// and returns the result as plain data.
    fn call_with_objects(&self, function: &starlark::values::OwnedFrozenValue) -> Result<serde_json::Value> {
        Module::with_temp_heap(|env| {
            // SAFETY: the value is kept alive by `env`'s frozen heap (add_reference),
            // and `env` outlives every use of it below. The safe `owned_value` cannot
            // be used here: it ties the value to a borrow of `env`, while
            // `Evaluator::new(&env)` needs it for the whole lifetime of `env`'s heap.
            let function = unsafe { function.owned_frozen_value(env.frozen_heap()) }.to_value();
            let objects = self.objects_value(env.heap());
            let mut eval = Evaluator::new(&env);
            eval.extra = Some(self);
            let result = eval.eval_function(function, &[objects], &[]).map_err(|e| self.error(&e))?;
            result.to_json_value()
        })
    }

    /// Runs every Domain's `_check(objects)`.
    fn run_checks(&self) -> Result<()> {
        for (name, domain) in &self.domains {
            let Ok((check, _)) = domain.get_any_visibility("_check") else {
                continue;
            };
            self.call_with_objects(&check).map_err(|e| match self.reported.borrow().as_ref() {
                Some(m) => anyhow!("{m}"),
                None => e.context(format!("checks of Domain {name}")),
            })?;
        }
        Ok(())
    }

    /// What `generate(objects)` of the Module Generator of `module` returns.
    fn call_generate(&self, module: &str) -> Result<serde_json::Value> {
        let frozen = self.module_generator(module)?;
        let generate = frozen
            .get("generate")
            .map_err(|_| anyhow!("Module Generator {module} has no generate(objects) function"))?;
        self.call_with_objects(&generate)
    }

    /// Checks all objects, then asks every Module Generator for its files.
    pub fn generate(&self) -> Result<BTreeMap<String, BTreeMap<String, FileRequest>>> {
        self.run_checks()?;
        let mut all = BTreeMap::new();
        for name in self.modules.keys() {
            all.insert(name.clone(), parse_files(name, self.call_generate(name)?)?);
        }
        Ok(all)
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
                self.module_test.set(false);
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

    /// A Domain with a `thing(name, n)` built-in whose `_check` refuses n < 0, and a
    /// Module `M` whose generator renders one file and fails on request.
    fn world(dir: &TempDir) -> Engine {
        dir.write(
            "domains/things/domain.star",
            r#"
def thing(name, n = 0):
    declare("thing", name = name, n = n)

def _check(objects):
    for t in objects.get("thing", []):
        if t.n < 0:
            error(t, "thing `%s`: n must not be negative" % t.name)
"#,
        );
        dir.write("modules/M/module.toml", "[module]\nname = \"M\"\n");
        dir.write(
            "modules/M/generator/module.star",
            r#"
def generate(objects):
    things = objects.get("thing", [])
    for t in things:
        if t.name == "fail":
            error(None, "M cannot generate `fail`")
    return {"M_Cfg.h": ("M_Cfg.h.j2", {"count": len(things), "big": hex(things[0].n) if things else ""})}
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
        let message = error_of(engine.generate());
        assert!(message.starts_with(&format!("{}:2:", config.display())), "{message}");
        assert!(message.contains("thing `a`: n must not be negative"), "{message}");
    }

    #[test]
    fn errors_of_a_module_generator_fall_back_to_the_config_source() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "thing(name = \"fail\")\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        let message = error_of(engine.generate());
        assert_eq!(message, format!("{}: M cannot generate `fail`", config.display()));
    }

    #[test]
    fn hex_takes_64_bit_values() {
        let dir = TempDir::new();
        let engine = world(&dir);
        let config = dir.write("config.star", "thing(name = \"a\", n = 0x18daf11012345678)\n");
        engine.run_file(&config, Role::Config).expect("config runs");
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
    fn a_module_generator_loads_only_its_depends() {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "");
        dir.write("modules/A/module.toml", "[module]\nname = \"A\"\n");
        dir.write("modules/A/generator/module.star", "load(\"@B\", \"x\")\ndef generate(objects):\n    return {}\n");
        dir.write("modules/B/module.toml", "[module]\nname = \"B\"\n");
        dir.write("modules/B/generator/module.star", "x = 1\ndef generate(objects):\n    return {}\n");
        let modules = ["A", "B"].map(|m| ModuleInfo::read(&dir.path().join("modules").join(m)).expect("module.toml"));
        let engine = Engine::new(&dir.path().join("domains"), modules.to_vec()).expect("engine");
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
            "load(\"//domains/d/shared.star\", \"twice\")\ndef generate(objects):\n    return {\"a.h\": (\"a.h.j2\", {\"n\": twice(objects[\"thing\"][0].n)})}\n",
        );
        let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
        let engine = Engine::new(&dir.path().join("domains"), vec![module]).expect("engine");
        let config = dir.write("config.star", "thing()\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        assert_eq!(engine.generate().expect("generates")["M"]["a.h"].context["n"], 6);
        // Loaded under a private name, it is not a Config Source built-in.
        let config = dir.write("config2.star", "_LIMIT\n");
        let message = error_of(engine.run_file(&config, Role::Config));
        assert!(message.contains("Variable `_LIMIT` not found"), "{message}");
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
            "def generate(objects):\n    return {\"a.h\": (\"a.h.j2\", {\"n\": len(objects[\"evaluated\"])})}\n",
        );
        let module = ModuleInfo::read(&dir.path().join("modules/M")).expect("module.toml");
        let engine = Engine::new(&dir.path().join("domains"), vec![module]).expect("engine");
        dir.write("networks/net.star", "load(\"../domains/d/shared.star\", \"LIMIT\")\nNET = LIMIT\n");
        let config = dir.write("apps/a/config.star", "load(\"../../networks/net.star\", \"NET\")\n");
        engine.run_file(&config, Role::Config).expect("config runs");
        assert_eq!(engine.generate().expect("generates")["M"]["a.h"].context["n"], 1);
    }

    #[test]
    fn loads_outside_domains_and_cycles_are_refused() {
        let cases = [
            ("load(\"//domains/../x.star\", \"x\")", "is not a .star file under domains/"),
            ("load(\"//domains/d/a.txt\", \"x\")", "is not a .star file under domains/"),
            ("load(\"other.star\", \"x\")", "only \"//domains/<path>.star\" can be loaded"),
            ("load(\"@M\", \"x\")", "only \"//domains/<path>.star\" can be loaded"),
            ("load(\"//domains/d/a.star\", \"x\")", "load cycle through"),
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
