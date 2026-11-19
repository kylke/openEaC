// SPDX-License-Identifier: Apache-2.0
//! Objects declared by a Config Source and a Target Description, checked, completed
//! with the objects the OS needs on every core (idle task, system counter and its
//! ISR) and given their ids and derived values. Templates only print this model.

use std::collections::{BTreeMap, BTreeSet};

use anyhow::{bail, Result};
use serde::Serialize;

// ---- declarations, as the Starlark built-ins collect them ----------------------------

/// `target(...)` in a Target Description.
#[derive(Debug, Clone)]
pub struct TargetDecl {
    /// Port symbol of the system timer interrupt source, e.g. `OS_ISR_SysTick_IRQn`.
    pub system_timer_irq: String,
    pub system_timer_clock_hz: u64,
    /// Logical interrupt priority of the system timer ISR (1 lowest).
    pub system_timer_isr_priority: u32,
    pub fpu: bool,
    pub location: String,
}

/// `os(...)` in a Config Source.
#[derive(Debug, Clone)]
pub struct OsDecl {
    pub hooks: Hooks,
    pub tick_us: u64,
    pub location: String,
}

#[derive(Debug, Clone, Copy, Default, Serialize)]
pub struct Hooks {
    pub startup: bool,
    pub shutdown: bool,
    pub error: bool,
    pub pretask: bool,
    pub posttask: bool,
}

/// `task(...)` in a Config Source.
#[derive(Debug, Clone)]
pub struct TaskDecl {
    pub name: String,
    pub priority: u32,
    pub autostart: bool,
    pub events: Vec<String>,
    pub stack_size: u32,
    pub location: String,
}

#[derive(Debug, Clone)]
pub enum AlarmActionDecl {
    ActivateTask(String),
    SetEvent { task: String, event: String },
}

/// `alarm(...)` in a Config Source.
#[derive(Debug, Clone)]
pub struct AlarmDecl {
    pub name: String,
    pub counter: String,
    pub action: AlarmActionDecl,
    pub location: String,
}

/// Everything declared by one Target Description and one Config Source.
#[derive(Debug, Default)]
pub struct Decls {
    pub targets: Vec<TargetDecl>,
    pub os: Vec<OsDecl>,
    pub tasks: Vec<TaskDecl>,
    pub alarms: Vec<AlarmDecl>,
}

// ---- the model the templates print ---------------------------------------------------

pub const DEFAULT_TICK_US: u64 = 1000;
pub const DEFAULT_STACK_SIZE: u32 = 1024;
/// Stack of the generated idle task, system stack and system timer ISR, in bytes.
const OS_STACK_SIZE: u32 = 1024;
const MAX_EVENTS: usize = 32;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum TaskKind {
    Extended,
    Basic,
    Idle,
}

#[derive(Debug, Serialize)]
pub struct Task {
    pub id: u32,
    pub name: String,
    pub kind: TaskKind,
    pub priority: u32,
    pub autostart: bool,
    /// C expression for `TaskAutoStartMode`.
    pub autostart_mode: &'static str,
    /// C expression for `EventAccessMask`.
    pub event_mask: String,
    pub stack_words: u32,
}

#[derive(Debug, Serialize)]
pub struct Event {
    pub name: String,
    /// C literal, e.g. `0x1U`.
    pub mask: String,
}

#[derive(Debug, Serialize)]
pub struct Counter {
    pub id: u32,
    pub name: String,
    pub tick_ns: u64,
}

#[derive(Debug, Serialize)]
pub struct Alarm {
    pub id: u32,
    pub name: String,
    pub counter: String,
    /// C statement run when the alarm expires.
    pub action: String,
}

#[derive(Debug, Serialize)]
pub struct Isr {
    pub id: u32,
    pub name: String,
    /// Name of the generated ISR body.
    pub body: String,
    pub source: String,
    pub priority: u32,
    pub stack_words: u32,
    /// Counter the ISR drives.
    pub counter: String,
}

#[derive(Debug, Serialize)]
pub struct ReadyQueueSlot {
    pub priority: u32,
    pub size: u32,
    /// C initializer list: every entry starts as OS_TASK_INVALID.
    pub init: String,
}

/// One Application's OS, as its Config describes it.
#[derive(Debug, Serialize)]
pub struct Os {
    pub tasks: Vec<Task>,
    pub extended_task_count: u32,
    pub idle_task: String,
    pub priority_max: u32,
    pub ready_queue: Vec<ReadyQueueSlot>,
    /// Conformance class, e.g. `OS_ECC1`.
    pub conformance: &'static str,
    pub events: Vec<Event>,
    pub events_per_task_max: u32,
    pub counters: Vec<Counter>,
    pub alarms: Vec<Alarm>,
    pub isrs: Vec<Isr>,
    pub isr2_priority_max: u32,
    pub hooks: Hooks,
    pub system_timer_clock_hz: u64,
    pub tick_us: u64,
    /// System timer cycles per OS tick.
    pub system_timer_reload: u64,
    pub system_stack_words: u32,
    pub fpu: bool,
}

/// Name of the idle task the Config Generator adds to each core.
pub fn idle_task_name(core: u32) -> String {
    format!("Os_IdleTask_Core{core}")
}

/// Name of the system counter the Config Generator adds to each core.
pub fn system_counter_name(core: u32) -> String {
    format!("SystemTimer_Core{core}")
}

fn system_timer_isr_name(core: u32) -> String {
    format!("Os_SysTimerIsr_Core{core}")
}

fn stack_words(location: &str, what: &str, bytes: u32) -> Result<u32> {
    if bytes == 0 || bytes % 8 != 0 {
        bail!("{location}: {what}: stack_size must be a positive multiple of 8 bytes, got {bytes}");
    }
    Ok(bytes / 4)
}

impl Os {
    /// Checks the declarations and builds the OS model (single core for now).
    pub fn from_decls(decls: Decls) -> Result<Self> {
        let core = 0;
        let target = match decls.targets.as_slice() {
            [t] => t,
            [] => bail!("the Target Description does not call target()"),
            [_, second, ..] => bail!("{}: target() called more than once", second.location),
        };
        let os = match decls.os.as_slice() {
            [] => None,
            [o] => Some(o),
            [_, second, ..] => bail!("{}: os() called more than once", second.location),
        };
        let hooks = os.map(|o| o.hooks).unwrap_or_default();
        let tick_us = os.map(|o| o.tick_us).unwrap_or(DEFAULT_TICK_US);
        if tick_us == 0 || (target.system_timer_clock_hz * tick_us) % 1_000_000 != 0 {
            let at = os.map(|o| o.location.as_str()).unwrap_or(&target.location);
            bail!(
                "{at}: a tick of {tick_us} us is not a whole number of system timer cycles at {} Hz",
                target.system_timer_clock_hz
            );
        }
        if target.system_timer_isr_priority == 0 {
            bail!("{}: system_timer_isr_priority must be at least 1", target.location);
        }

        // Every object name becomes a C macro: they share one namespace.
        let idle = idle_task_name(core);
        let counter = system_counter_name(core);
        let timer_isr = system_timer_isr_name(core);
        let mut names: BTreeMap<String, String> = BTreeMap::new();
        for generated in [&idle, &counter, &timer_isr] {
            names.insert(generated.clone(), "generated by the Config Generator".into());
        }
        let mut claim = |name: &str, location: &str| -> Result<()> {
            if let Some(first) = names.get(name) {
                bail!("{location}: name `{name}` already used ({first})");
            }
            names.insert(name.to_string(), format!("declared at {location}"));
            Ok(())
        };
        for t in &decls.tasks {
            claim(&t.name, &t.location)?;
        }
        for a in &decls.alarms {
            claim(&a.name, &a.location)?;
        }

        // Events: one bit each, assigned by name.
        let mut event_names = BTreeSet::new();
        for t in &decls.tasks {
            let mut own = BTreeSet::new();
            for e in &t.events {
                if !own.insert(e) {
                    bail!("{}: task `{}` lists event `{e}` twice", t.location, t.name);
                }
                event_names.insert(e.clone());
            }
        }
        for e in &event_names {
            let user = decls.tasks.iter().find(|t| t.events.contains(e)).expect("event comes from a task");
            claim(e, &user.location)?;
        }
        if event_names.len() > MAX_EVENTS {
            bail!("{} events declared; at most {MAX_EVENTS} are supported", event_names.len());
        }
        let events: Vec<Event> = event_names
            .iter()
            .enumerate()
            .map(|(bit, name)| Event { name: name.clone(), mask: format!("{:#x}U", 1u64 << bit) })
            .collect();

        // Tasks: extended, then basic, then idle; by name within each group.
        for t in &decls.tasks {
            if t.priority == 0 {
                bail!("{}: task `{}`: priority 0 is reserved for the idle task", t.location, t.name);
            }
        }
        let mut ordered: Vec<&TaskDecl> = decls.tasks.iter().collect();
        ordered.sort_by(|a, b| a.events.is_empty().cmp(&b.events.is_empty()).then_with(|| a.name.cmp(&b.name)));
        let mut tasks = Vec::new();
        for t in ordered {
            tasks.push(Task {
                id: 0,
                name: t.name.clone(),
                kind: if t.events.is_empty() { TaskKind::Basic } else { TaskKind::Extended },
                priority: t.priority,
                autostart: t.autostart,
                autostart_mode: if t.autostart { "OSDEFAULTAPPMODE" } else { "OS_NULL_APPMODE" },
                event_mask: if t.events.is_empty() { "0U".into() } else { t.events.join(" | ") },
                stack_words: stack_words(&t.location, &format!("task `{}`", t.name), t.stack_size)?,
            });
        }
        tasks.push(Task {
            id: 0,
            name: idle.clone(),
            kind: TaskKind::Idle,
            priority: 0,
            autostart: true,
            autostart_mode: "OS_ALL_APPMODE",
            event_mask: "0U".into(),
            stack_words: OS_STACK_SIZE / 4,
        });
        for (id, t) in tasks.iter_mut().enumerate() {
            t.id = id as u32;
        }
        let extended_task_count = tasks.iter().filter(|t| t.kind == TaskKind::Extended).count() as u32;

        // Ready queue: one slot per priority, as many entries as tasks at that priority.
        let priority_max = tasks.iter().map(|t| t.priority).max().unwrap_or(0) + 1;
        let ready_queue = (0..priority_max)
            .map(|p| {
                let size = (tasks.iter().filter(|t| t.priority == p).count() as u32).max(1);
                ReadyQueueSlot { priority: p, size, init: vec!["OS_TASK_INVALID"; size as usize].join(", ") }
            })
            .collect();
        let shared_priority = tasks.iter().any(|a| tasks.iter().any(|b| a.id != b.id && a.priority == b.priority));
        let conformance = match (extended_task_count > 0, shared_priority) {
            (true, false) => "OS_ECC1",
            (true, true) => "OS_ECC2",
            (false, false) => "OS_BCC1",
            (false, true) => "OS_BCC2",
        };

        // Alarms, by name.
        let mut alarm_decls: Vec<&AlarmDecl> = decls.alarms.iter().collect();
        alarm_decls.sort_by(|a, b| a.name.cmp(&b.name));
        let mut alarms = Vec::new();
        for (id, a) in alarm_decls.into_iter().enumerate() {
            if a.counter != counter {
                bail!("{}: alarm `{}`: unknown counter `{}` (available: {counter})", a.location, a.name, a.counter);
            }
            let find_task = |name: &str| {
                decls.tasks.iter().find(|t| t.name == name).ok_or_else(|| {
                    anyhow::anyhow!("{}: alarm `{}`: unknown task `{name}`", a.location, a.name)
                })
            };
            let action = match &a.action {
                AlarmActionDecl::ActivateTask(task) => {
                    find_task(task)?;
                    format!("(void)ActivateTask({task});")
                }
                AlarmActionDecl::SetEvent { task, event } => {
                    if !find_task(task)?.events.contains(event) {
                        bail!("{}: alarm `{}`: task `{task}` has no event `{event}`", a.location, a.name);
                    }
                    format!("(void)SetEvent({task}, {event});")
                }
            };
            alarms.push(Alarm { id: id as u32, name: a.name.clone(), counter: a.counter.clone(), action });
        }

        let isrs = vec![Isr {
            id: 0,
            name: timer_isr,
            body: format!("Os_Isr_SysTimer_Core{core}"),
            source: target.system_timer_irq.clone(),
            priority: target.system_timer_isr_priority,
            stack_words: OS_STACK_SIZE / 4,
            counter: counter.clone(),
        }];
        let isr2_priority_max = isrs.iter().map(|i| i.priority).max().unwrap_or(0);

        Ok(Self {
            events_per_task_max: decls.tasks.iter().map(|t| t.events.len() as u32).max().unwrap_or(0),
            tasks,
            extended_task_count,
            idle_task: idle,
            priority_max,
            ready_queue,
            conformance,
            events,
            counters: vec![Counter { id: 0, name: counter, tick_ns: tick_us * 1000 }],
            alarms,
            isrs,
            isr2_priority_max,
            hooks,
            system_timer_clock_hz: target.system_timer_clock_hz,
            tick_us,
            system_timer_reload: target.system_timer_clock_hz * tick_us / 1_000_000,
            system_stack_words: OS_STACK_SIZE / 4,
            fpu: target.fpu,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn target() -> TargetDecl {
        TargetDecl {
            system_timer_irq: "IRQ".into(),
            system_timer_clock_hz: 25_000_000,
            system_timer_isr_priority: 2,
            fpu: false,
            location: "target.star:1".into(),
        }
    }

    fn task(name: &str, priority: u32, events: &[&str]) -> TaskDecl {
        TaskDecl {
            name: name.into(),
            priority,
            autostart: false,
            events: events.iter().map(|e| e.to_string()).collect(),
            stack_size: DEFAULT_STACK_SIZE,
            location: format!("config.star:{name}"),
        }
    }

    fn alarm(name: &str, action: AlarmActionDecl) -> AlarmDecl {
        AlarmDecl { name: name.into(), counter: system_counter_name(0), action, location: format!("config.star:{name}") }
    }

    fn os(tasks: Vec<TaskDecl>, alarms: Vec<AlarmDecl>) -> Result<Os> {
        Os::from_decls(Decls { targets: vec![target()], os: vec![], tasks, alarms })
    }

    #[test]
    fn task_ids_follow_contract_order_and_ignore_declaration_order() {
        let os = os(vec![task("Zeta", 1, &[]), task("Beta", 2, &["Ev"]), task("Alpha", 3, &[]), task("Alef", 4, &["Ev"])], vec![])
            .unwrap();
        let order: Vec<_> = os.tasks.iter().map(|t| (t.id, t.name.as_str(), t.kind)).collect();
        assert_eq!(
            order,
            vec![
                (0, "Alef", TaskKind::Extended),
                (1, "Beta", TaskKind::Extended),
                (2, "Alpha", TaskKind::Basic),
                (3, "Zeta", TaskKind::Basic),
                (4, "Os_IdleTask_Core0", TaskKind::Idle),
            ]
        );
        assert_eq!(os.extended_task_count, 2);
    }

    #[test]
    fn event_masks_are_assigned_by_name_and_shared_between_tasks() {
        let os = os(vec![task("A", 1, &["EvZ", "EvA"]), task("B", 2, &["EvZ"])], vec![]).unwrap();
        let masks: Vec<_> = os.events.iter().map(|e| (e.name.as_str(), e.mask.as_str())).collect();
        assert_eq!(masks, vec![("EvA", "0x1U"), ("EvZ", "0x2U")]);
        assert_eq!(os.tasks[0].event_mask, "EvZ | EvA");
        assert_eq!(os.events_per_task_max, 2);
    }

    #[test]
    fn ready_queue_has_one_slot_per_priority_and_conformance_follows() {
        let os = os(vec![task("A", 2, &["Ev"]), task("B", 2, &[])], vec![]).unwrap();
        let sizes: Vec<_> = os.ready_queue.iter().map(|s| s.size).collect();
        assert_eq!(sizes, vec![1, 1, 2]);
        assert_eq!(os.ready_queue[2].init, "OS_TASK_INVALID, OS_TASK_INVALID");
        assert_eq!(os.conformance, "OS_ECC2");
    }

    #[test]
    fn alarm_actions_are_checked_against_tasks_and_events() {
        let set = |task: &str, event: &str| AlarmActionDecl::SetEvent { task: task.into(), event: event.into() };
        let ok = os(vec![task("A", 1, &["Ev"])], vec![alarm("Al", set("A", "Ev"))]).unwrap();
        assert_eq!(ok.alarms[0].action, "(void)SetEvent(A, Ev);");

        let err = os(vec![task("A", 1, &[])], vec![alarm("Al", set("A", "Ev"))]).unwrap_err();
        assert_eq!(err.to_string(), "config.star:Al: alarm `Al`: task `A` has no event `Ev`");
        let err = os(vec![], vec![alarm("Al", AlarmActionDecl::ActivateTask("Nope".into()))]).unwrap_err();
        assert_eq!(err.to_string(), "config.star:Al: alarm `Al`: unknown task `Nope`");
    }

    #[test]
    fn names_are_unique_across_objects_including_generated_ones() {
        let err = os(vec![task("A", 1, &[]), task("A", 2, &[])], vec![]).unwrap_err();
        assert_eq!(err.to_string(), "config.star:A: name `A` already used (declared at config.star:A)");
        let err = os(vec![task("Os_IdleTask_Core0", 1, &[])], vec![]).unwrap_err();
        assert!(err.to_string().contains("generated by the Config Generator"));
        let err = os(vec![task("A", 1, &["B"]), task("B", 2, &[])], vec![]).unwrap_err();
        assert_eq!(err.to_string(), "config.star:A: name `B` already used (declared at config.star:B)");
    }

    #[test]
    fn priority_zero_and_odd_stacks_are_rejected() {
        assert!(os(vec![task("A", 0, &[])], vec![]).is_err());
        let mut t = task("A", 1, &[]);
        t.stack_size = 100;
        assert!(os(vec![t], vec![]).is_err());
    }

    #[test]
    fn tick_must_be_a_whole_number_of_timer_cycles() {
        let decls = |tick_us| Decls {
            targets: vec![TargetDecl { system_timer_clock_hz: 3, ..target() }],
            os: vec![OsDecl { hooks: Hooks::default(), tick_us, location: "config.star:os".into() }],
            tasks: vec![],
            alarms: vec![],
        };
        assert!(Os::from_decls(decls(1000)).is_err());
        assert!(Os::from_decls(decls(1_000_000)).is_ok());
    }
}
