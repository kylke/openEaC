// SPDX-License-Identifier: Apache-2.0
//! Evaluates a Target Description and a Config Source (Starlark) and collects
//! the objects they declare.

use std::cell::RefCell;
use std::path::Path;

use anyhow::{anyhow, bail, Context, Result};
use starlark::any::ProvidesStaticType;
use starlark::environment::{GlobalsBuilder, Module};
use starlark::eval::Evaluator;
use starlark::starlark_module;
use starlark::syntax::{AstModule, Dialect};
use starlark::values::list::UnpackList;
use starlark::values::none::NoneType;

use crate::model::{
    system_counter_name, AlarmActionDecl, AlarmDecl, Decls, Hooks, OsDecl, TargetDecl, TaskDecl, DEFAULT_STACK_SIZE,
    DEFAULT_TICK_US,
};

/// Objects declared while the Starlark files run.
#[derive(Default, ProvidesStaticType)]
struct Declared(RefCell<Decls>);

fn declared<'a>(eval: &Evaluator<'_, 'a, '_>) -> &'a Declared {
    eval.extra
        .and_then(|e| e.downcast_ref::<Declared>())
        .expect("Starlark evaluated without a Declared collector")
}

fn caller_location(eval: &Evaluator) -> String {
    eval.call_stack_top_location().map(|l| l.to_string()).unwrap_or_else(|| "<unknown>".into())
}

fn non_negative(location: &str, what: &str, value: i32) -> Result<u32> {
    u32::try_from(value).map_err(|_| anyhow!("{location}: {what} must not be negative, got {value}"))
}

/// Built-in functions of Target Descriptions and Config Sources.
#[starlark_module]
fn builtins(builder: &mut GlobalsBuilder) {
    /// Target Description: facts about the board.
    fn target(
        #[starlark(require = named)] system_timer_irq: String,
        #[starlark(require = named)] system_timer_clock_hz: i32,
        #[starlark(require = named)] system_timer_isr_priority: i32,
        #[starlark(require = named, default = false)] fpu: bool,
        eval: &mut Evaluator,
    ) -> anyhow::Result<NoneType> {
        let location = caller_location(eval);
        let decl = TargetDecl {
            system_timer_irq,
            system_timer_clock_hz: non_negative(&location, "system_timer_clock_hz", system_timer_clock_hz)?.into(),
            system_timer_isr_priority: non_negative(&location, "system_timer_isr_priority", system_timer_isr_priority)?,
            fpu,
            location,
        };
        declared(eval).0.borrow_mut().targets.push(decl);
        Ok(NoneType)
    }

    /// OS-wide settings: hooks the Application implements, tick length.
    fn os(
        #[starlark(require = named, default = false)] startup_hook: bool,
        #[starlark(require = named, default = false)] shutdown_hook: bool,
        #[starlark(require = named, default = false)] error_hook: bool,
        #[starlark(require = named, default = false)] pretask_hook: bool,
        #[starlark(require = named, default = false)] posttask_hook: bool,
        #[starlark(require = named, default = DEFAULT_TICK_US as i32)] tick_us: i32,
        eval: &mut Evaluator,
    ) -> anyhow::Result<NoneType> {
        let location = caller_location(eval);
        let decl = OsDecl {
            hooks: Hooks {
                startup: startup_hook,
                shutdown: shutdown_hook,
                error: error_hook,
                pretask: pretask_hook,
                posttask: posttask_hook,
            },
            tick_us: non_negative(&location, "tick_us", tick_us)?.into(),
            location,
        };
        declared(eval).0.borrow_mut().os.push(decl);
        Ok(NoneType)
    }

    /// A task. A task with events is an extended task. `stack_size` is in bytes.
    fn task(
        #[starlark(require = named)] name: String,
        #[starlark(require = named)] priority: i32,
        #[starlark(require = named, default = false)] autostart: bool,
        #[starlark(require = named)] events: Option<UnpackList<String>>,
        #[starlark(require = named, default = DEFAULT_STACK_SIZE as i32)] stack_size: i32,
        eval: &mut Evaluator,
    ) -> anyhow::Result<NoneType> {
        let location = caller_location(eval);
        let decl = TaskDecl {
            priority: non_negative(&location, &format!("task `{name}`: priority"), priority)?,
            stack_size: non_negative(&location, &format!("task `{name}`: stack_size"), stack_size)?,
            name,
            autostart,
            events: events.map(|e| e.items).unwrap_or_default(),
            location,
        };
        declared(eval).0.borrow_mut().tasks.push(decl);
        Ok(NoneType)
    }

    /// An alarm on a counter (default: the system counter), with exactly one action:
    /// `activate = "<task>"`, or `set_event = "<event>"` together with `task = "<task>"`.
    fn alarm(
        #[starlark(require = named)] name: String,
        #[starlark(require = named)] counter: Option<String>,
        #[starlark(require = named)] activate: Option<String>,
        #[starlark(require = named)] set_event: Option<String>,
        #[starlark(require = named)] task: Option<String>,
        eval: &mut Evaluator,
    ) -> anyhow::Result<NoneType> {
        let location = caller_location(eval);
        let action = match (activate, set_event, task) {
            (Some(task), None, None) => AlarmActionDecl::ActivateTask(task),
            (None, Some(event), Some(task)) => AlarmActionDecl::SetEvent { task, event },
            (None, Some(_), None) => bail!("{location}: alarm `{name}`: set_event needs task"),
            _ => bail!("{location}: alarm `{name}`: give either activate, or set_event with task"),
        };
        let decl = AlarmDecl { name, counter: counter.unwrap_or_else(|| system_counter_name(0)), action, location };
        declared(eval).0.borrow_mut().alarms.push(decl);
        Ok(NoneType)
    }
}

fn eval_file(path: &Path, declared: &Declared) -> Result<()> {
    let text = std::fs::read_to_string(path).with_context(|| format!("reading {}", path.display()))?;
    let ast = AstModule::parse(&path.display().to_string(), text, &Dialect::Standard).map_err(|e| anyhow!("{e}"))?;
    let globals = GlobalsBuilder::standard().with(builtins).build();
    Module::with_temp_heap(|module| {
        let mut eval = Evaluator::new(&module);
        eval.extra = Some(declared);
        eval.eval_module(ast, &globals).map(|_| ()).map_err(|e| anyhow!("{e}"))
    })
}

/// Runs the Target Description, then the Config Source, and returns what they declare.
pub fn evaluate(target: &Path, config: &Path) -> Result<Decls> {
    let declared = Declared::default();
    eval_file(target, &declared)?;
    let target_count = declared.0.borrow().targets.len();
    eval_file(config, &declared)?;
    if declared.0.borrow().targets.len() != target_count {
        bail!("{}: target() belongs in the Target Description, not in a Config Source", config.display());
    }
    Ok(declared.0.into_inner())
}
