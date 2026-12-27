// SPDX-License-Identifier: Apache-2.0
//! Evaluating the Starlark files: the Domains and Module Generators, each once,
//! the user's files (Target Description, Config Source, networks), what each may
//! `load()`, and the Rules and the generator they declare.

use std::path::{Path, PathBuf};
use std::rc::Rc;

use anyhow::{anyhow, bail, Context, Result};
use starlark::environment::{FrozenModule, Module};
use starlark::eval::{Evaluator, FileLoader};
use starlark::syntax::{AstModule, Dialect};
use starlark::values::list::ListRef;
use starlark::values::tuple::TupleRef;
use starlark::values::FrozenValue;

use super::natives::strings;
use super::{Engine, Generator, Rule};
fn dialect() -> Dialect {
    Dialect { enable_load: true, ..Dialect::Extended }
}

pub(super) fn parse(path: &Path) -> Result<AstModule> {
    let text = std::fs::read_to_string(path).with_context(|| format!("reading {}", path.display()))?;
    AstModule::parse(&path.display().to_string(), text, &dialect()).map_err(|e| anyhow!("{e}"))
}

/// `load()` for Target Descriptions, Config Sources and test files: other such files
/// (e.g. a Network Description, or a helper the tests share), relative to the
/// loading file's directory. A file under `domains/` (e.g. the network model a
/// Network Description loads) is the one Domains and Module Generators load,
/// evaluated once.
pub(super) struct UserLoader<'a> {
    pub(super) engine: &'a Engine,
    pub(super) dir: PathBuf,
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
pub(super) fn rules_of(frozen: &FrozenModule, owner: &str, file: &Path) -> Result<Vec<Rule>> {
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
    /// The file `domains/<relative>` (a Domain, or Starlark it shares), evaluated once.
    pub(super) fn domain_library(&self, relative: &str) -> Result<FrozenModule> {
        let relative = Path::new(relative);
        let plain = relative.components().all(|c| matches!(c, std::path::Component::Normal(_)));
        if !plain || relative.extension().is_none_or(|e| e != "star") {
            bail!("{} is not a .star file under domains/", relative.display());
        }
        self.library(&self.domains_root.join(relative), None)
    }

    /// The file `name` in `dir` (`load(":<name>")`), evaluated once.
    pub(super) fn sibling_library(&self, dir: &Path, name: &str, module: Option<&str>) -> Result<FrozenModule> {
        let file = Path::new(name);
        let plain =
            file.components().count() == 1 && matches!(file.components().next(), Some(std::path::Component::Normal(_)));
        if !plain || file.extension().is_none_or(|e| e != "star") {
            bail!("{name} is not a .star file next to the loading one");
        }
        self.library(&dir.join(file), module)
    }

    /// A library file, evaluated once; a load cycle is an error.
    pub(super) fn library(&self, path: &Path, module: Option<&str>) -> Result<FrozenModule> {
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
    pub(super) fn under_domains(&self, file: &Path) -> Option<String> {
        let file = file.canonicalize().ok().filter(|f| f.extension().is_some_and(|e| e == "star"))?;
        let root = self.domains_root.canonicalize().ok()?;
        file.strip_prefix(root).ok().map(|r| r.to_string_lossy().into_owned())
    }

    /// Evaluates a Domain or Module Generator file into a frozen module.
    pub(super) fn eval_lib_file(&self, path: &Path, module: Option<&str>) -> Result<FrozenModule> {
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
    pub(super) fn module_generator(&self, name: &str) -> Result<FrozenModule> {
        let info = self.modules.get(name).ok_or_else(|| anyhow!("Module {name} is not used by this Application"))?;
        self.library(&info.generator_file(), Some(name))
    }

    /// What the Module Generator of `name` declares with `generator()`.
    pub(super) fn generator(&self, name: &str) -> Result<Rc<Generator>> {
        if let Some(g) = self.generators.borrow().get(name) {
            return Ok(g.clone());
        }
        let generator = Rc::new(generator_of(&self.module_generator(name)?, name)?);
        self.generators.borrow_mut().insert(name.to_string(), generator.clone());
        Ok(generator)
    }

    /// The Rules of Module `name` (its `generator/rules.star`, if any).
    pub(super) fn rules_of_module(&self, name: &str) -> Result<Rc<Vec<Rule>>> {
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

    pub(super) fn with_domain_builtins(&self, env: &Module) {
        for (_, domain) in &self.domains {
            env.import_public_symbols(domain);
        }
    }

    /// Evaluates a Target Description, a Config Source, or a file one of them or a
    /// test loads (e.g. a Network Description).
    pub(super) fn eval_user_file(&self, path: &Path) -> Result<FrozenModule> {
        let key = std::fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
        if !self.user_loading.borrow_mut().insert(key.clone()) {
            bail!("load cycle through {}", path.display());
        }
        let result = self.eval_user_file_once(path);
        self.user_loading.borrow_mut().remove(&key);
        result
    }

    pub(super) fn eval_user_file_once(&self, path: &Path) -> Result<FrozenModule> {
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
}
