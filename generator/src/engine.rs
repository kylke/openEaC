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

mod load;
mod natives;
mod stages;

use std::cell::{Cell, RefCell};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::rc::Rc;

use anyhow::{anyhow, bail, Context, Result};
use starlark::any::ProvidesStaticType;
use starlark::environment::{FrozenModule, Globals, GlobalsBuilder, LibraryExtension, Module};
use starlark::eval::Evaluator;
use starlark::values::OwnedFrozenValue;

use load::{parse, rules_of, UserLoader};
use natives::{lib_natives, test_natives};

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

#[cfg(test)]
mod tests;
