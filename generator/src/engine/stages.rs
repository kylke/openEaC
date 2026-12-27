// SPDX-License-Identifier: Apache-2.0
//! Validation, then Generation (adr/0012): running the Rules and the Module
//! Generators, each with the kinds of objects it reads.

use std::collections::{BTreeMap, BTreeSet};

use anyhow::{anyhow, bail, Result};
use starlark::environment::Module;
use starlark::eval::Evaluator;
use starlark::values::structs::AllocStruct;
use starlark::values::{Heap, OwnedFrozenValue, Value};

use super::{Engine, Failure, FileRequest, Phase, Rule};
impl Engine {
    /// The objects of the kinds in `reads`, as a Starlark struct: kind -> list of
    /// structs, in declaration order. Any other kind is not there.
    pub(super) fn objects_value<'v>(&self, heap: Heap<'v>, reads: &[String]) -> Value<'v> {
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
    pub(super) fn call_with_objects(&self, function: &OwnedFrozenValue, reads: &[String]) -> Result<serde_json::Value> {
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
    pub(super) fn run_stage<'a>(&self, rules: impl IntoIterator<Item = &'a Rule>) -> Result<()> {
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
    pub(super) fn validate_modules(&self, modules: &[String]) -> Result<()> {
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
    pub(super) fn call_generate(&self, module: &str) -> Result<serde_json::Value> {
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
}

/// `generate()` returns {file name: (template, context)}.
pub(super) fn parse_files(module: &str, value: serde_json::Value) -> Result<BTreeMap<String, FileRequest>> {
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
