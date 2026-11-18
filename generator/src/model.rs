// SPDX-License-Identifier: Apache-2.0
//! Domain objects declared by a Config Source, checked and given their ids.

use anyhow::{bail, Result};

/// A task as declared in the Config Source.
#[derive(Debug, Clone)]
pub struct TaskDecl {
    pub name: String,
    pub priority: u32,
    pub autostart: bool,
    pub events: Vec<String>,
    /// Where it was declared (`file:line:col`), for error messages.
    pub location: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "snake_case")]
pub enum TaskKind {
    Extended,
    Basic,
    Idle,
}

/// A task with its id, as the Config writes it.
#[derive(Debug, Clone, serde::Serialize)]
pub struct Task {
    pub id: u32,
    pub name: String,
    pub kind: TaskKind,
    pub priority: u32,
    pub autostart: bool,
}

/// Everything one Application's Config is generated from.
#[derive(Debug, Default)]
pub struct Application {
    pub tasks: Vec<Task>,
}

/// Name of the idle task the Config Generator adds to each core.
pub fn idle_task_name(core: u32) -> String {
    format!("Os_IdleTask_Core{core}")
}

impl Application {
    /// Checks the declared tasks and assigns ids in Config Contract order:
    /// extended tasks, then basic tasks, then the idle task; by name within each group,
    /// so reordering the Config Source never renumbers anything.
    pub fn from_decls(decls: Vec<TaskDecl>) -> Result<Self> {
        let idle = idle_task_name(0);
        for (i, t) in decls.iter().enumerate() {
            if t.name == idle {
                bail!("{}: task name `{}` is reserved for the generated idle task", t.location, t.name);
            }
            if t.priority == 0 {
                bail!("{}: task `{}`: priority 0 is reserved for the idle task", t.location, t.name);
            }
            if let Some(first) = decls[..i].iter().find(|o| o.name == t.name) {
                bail!("{}: task `{}` already declared at {}", t.location, t.name, first.location);
            }
        }

        let mut ordered: Vec<(TaskKind, &TaskDecl)> = decls
            .iter()
            .map(|t| (if t.events.is_empty() { TaskKind::Basic } else { TaskKind::Extended }, t))
            .collect();
        ordered.sort_by(|(ka, a), (kb, b)| {
            (*ka == TaskKind::Basic).cmp(&(*kb == TaskKind::Basic)).then_with(|| a.name.cmp(&b.name))
        });

        let mut tasks: Vec<Task> = ordered
            .into_iter()
            .map(|(kind, t)| Task {
                id: 0,
                name: t.name.clone(),
                kind,
                priority: t.priority,
                autostart: t.autostart,
            })
            .collect();
        tasks.push(Task { id: 0, name: idle, kind: TaskKind::Idle, priority: 0, autostart: true });
        for (id, t) in tasks.iter_mut().enumerate() {
            t.id = id as u32;
        }
        Ok(Self { tasks })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decl(name: &str, priority: u32, events: &[&str]) -> TaskDecl {
        TaskDecl {
            name: name.into(),
            priority,
            autostart: false,
            events: events.iter().map(|e| e.to_string()).collect(),
            location: format!("config.star:{name}"),
        }
    }

    #[test]
    fn ids_follow_contract_order_and_ignore_declaration_order() {
        let app = Application::from_decls(vec![
            decl("Zeta", 1, &[]),
            decl("Beta", 2, &["Ev"]),
            decl("Alpha", 3, &[]),
            decl("Alef", 1, &["Ev"]),
        ])
        .unwrap();
        let order: Vec<_> = app.tasks.iter().map(|t| (t.id, t.name.as_str(), t.kind)).collect();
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
    }

    #[test]
    fn duplicate_names_report_both_locations() {
        let err = Application::from_decls(vec![decl("A", 1, &[]), decl("A", 2, &[])]).unwrap_err();
        assert_eq!(err.to_string(), "config.star:A: task `A` already declared at config.star:A");
    }

    #[test]
    fn priority_zero_is_reserved() {
        assert!(Application::from_decls(vec![decl("A", 0, &[])]).is_err());
    }
}
