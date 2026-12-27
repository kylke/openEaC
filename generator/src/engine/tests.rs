// SPDX-License-Identifier: Apache-2.0
//! Tests of the engine, on a small world of one Domain and one Module.

use super::stages::parse_files;
use super::*;
use crate::testutil::TempDir;

/// A Domain with a `thing(name, n)` built-in whose Rule refuses n < 0, and a
/// Module `M` whose Rule refuses a thing named `fail` and whose generator
/// renders one file.
fn world(dir: &TempDir) -> Engine {
    dir.write("domains/things/domain.star", "def thing(name, n = 0):\n    declare(\"thing\", name = name, n = n)\n");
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
fn a_module_generator_loads_only_its_depends() {
    // also one that has depends, but not B: the check looks for B among them
    for depends in ["", "depends = [\"C\"]\n"] {
        let dir = TempDir::new();
        dir.write("domains/d/domain.star", "");
        dir.write("modules/A/module.toml", &format!("[module]\nname = \"A\"\n{depends}"));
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
        assert!(message.contains("cannot load @B: not in `depends` of its module.toml"), "{depends}: {message}");
    }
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
