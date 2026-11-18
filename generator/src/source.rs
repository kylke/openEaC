// SPDX-License-Identifier: Apache-2.0
//! Evaluates a Starlark Config Source and collects the objects it declares.

use std::cell::RefCell;
use std::path::Path;

use anyhow::{anyhow, Context, Result};
use starlark::any::ProvidesStaticType;
use starlark::environment::{GlobalsBuilder, Module};
use starlark::eval::Evaluator;
use starlark::starlark_module;
use starlark::syntax::{AstModule, Dialect};
use starlark::values::list::UnpackList;
use starlark::values::none::NoneType;

use crate::model::TaskDecl;

/// Objects declared while a Config Source runs.
#[derive(Default, ProvidesStaticType)]
struct Declared {
    tasks: RefCell<Vec<TaskDecl>>,
}

fn declared<'a>(eval: &Evaluator<'_, 'a, '_>) -> &'a Declared {
    eval.extra
        .and_then(|e| e.downcast_ref::<Declared>())
        .expect("Config Source evaluated without a Declared collector")
}

fn caller_location(eval: &Evaluator) -> String {
    eval.call_stack_top_location().map(|l| l.to_string()).unwrap_or_else(|| "<unknown>".into())
}

/// Built-in functions a Config Source can call.
#[starlark_module]
fn config_builtins(builder: &mut GlobalsBuilder) {
    /// Declares a task. A task with events is an extended task.
    fn task(
        #[starlark(require = named)] name: String,
        #[starlark(require = named)] priority: i32,
        #[starlark(require = named, default = false)] autostart: bool,
        #[starlark(require = named)] events: Option<UnpackList<String>>,
        eval: &mut Evaluator,
    ) -> anyhow::Result<NoneType> {
        let location = caller_location(eval);
        let priority = u32::try_from(priority)
            .map_err(|_| anyhow!("{location}: task `{name}`: priority must not be negative"))?;
        declared(eval).tasks.borrow_mut().push(TaskDecl {
            name,
            priority,
            autostart,
            events: events.map(|e| e.items).unwrap_or_default(),
            location,
        });
        Ok(NoneType)
    }
}

/// Runs the Config Source at `path` and returns the tasks it declares.
pub fn evaluate(path: &Path) -> Result<Vec<TaskDecl>> {
    let text = std::fs::read_to_string(path).with_context(|| format!("reading {}", path.display()))?;
    let ast = AstModule::parse(&path.display().to_string(), text, &Dialect::Standard)
        .map_err(|e| anyhow!("{e}"))?;
    let globals = GlobalsBuilder::standard().with(config_builtins).build();
    let declared = Declared::default();
    Module::with_temp_heap(|module| {
        let mut eval = Evaluator::new(&module);
        eval.extra = Some(&declared);
        eval.eval_module(ast, &globals).map(|_| ()).map_err(|e| anyhow!("{e}"))
    })?;
    Ok(declared.tasks.into_inner())
}
