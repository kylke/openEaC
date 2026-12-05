---
status: accepted, amends ADR-0005
---

# Validation before Generation, through declared Rules

The conditions a Config Source must meet were checked in four places: Domain built-ins (at the call), each Domain's `_check(objects)`, `network.star`'s `fail()`, and inside each Module Generator's `generate()`. The first error stopped the run, nothing said which AUTOSAR requirement a check enforced, and checks were mixed with the code that produces the Config. We want the generated Configs to respect AUTOSAR's rules, new Rules to be easy to add, and the Generation of a Module to be cacheable later.

So the Config Generator runs two phases, and offers an API for each:

1. **Validation.** A **Rule** is declared on its own, in `domains/<name>/rules.star` (Domain Rules) or `modules/<Name>/generator/rules.star` (Module Rules):

   ```python
   rule(
       name = "alarm-event-on-extended-task",
       reads = ["alarm", "task"],
       autosar = ["SWS_Os_xxxxx"],   # optional: the requirements it enforces
       check = _alarm_event_on_extended_task,   # fn(objects), reports with error(obj, msg)
   )
   ```

   The Validation of a Module runs, in two stages, every Domain Rule, then (only if those passed, so they may assume valid Domain objects) the Module's own Rules and those of the Modules in its `depends`, transitively. Within a stage every Rule runs: all errors are collected and reported sorted by location, each followed by its Rule (`[Os/task-priority-range]`). Rules of one stage do not assume another Rule passed.
2. **Generation.** A Module Generator declares `generator(reads = [...], generate = fn)`. The Config Generator refuses to generate a Module whose Validation has not passed in this run, and refuses `error()` during Generation: a condition on the Config Source is a Rule. `fail()` remains for internal bugs. AUTOSAR properties of values only the generator computes (handle ids zero-based and consecutive, each Rx Pdu's HRH on its own controller) are asserted by the Module Generator's `tests/*.star` on `generate()`'s output, not by Rules.

Both phases hand a function only the objects of the kinds it declares in `reads`; asking for another kind is an error, never an empty list. A helper loaded from another Module (PduR's `ecu_frames`) sees the kinds of its caller, which must declare them.

Further rules:

- Built-ins only declare (Starlark type annotations still reject a wrong type at the call); every other condition is a Rule. `_check` is removed.
- Constants shared by a `rules.star` and its `module.star` (an OS limit) live in a sibling file both load with `load(":<file>.star", ...)`. A `rules.star` may load what its owner may load.
- Every Rule has a test that makes it fail: `domain-<name>-tests` and `generator-<Module>-tests` fail on a declared Rule no `assert_fails` triggers. `eac-config rules` lists every Rule with its owner, `reads` and `autosar` references, the input of a review against the AUTOSAR specifications.
- Where Upstream deviates from AUTOSAR, Upstream wins (the Config Contract follows it, ADR-0006): the Rule names the requirement it relaxes and the Module's README lists the deviation.
- `domains/communication/network.star` keeps its `fail()`s: they decide whether a Network Description is well formed, for every tool that evaluates it (netsim too), before Validation. How an Application uses a network (`implements`, `receive`) is checked by Rules of the Communication Domain.

`reads` is what a cache needs. None is implemented yet. The intended one caches Generation per Module, in the build directory, keyed by the objects it reads, its generator files (with everything they `load()`), `modules()`, the Module Test flag, the Config Generator's build and the hash of the files it wrote; `--check` never uses it. Validation always runs.

## Considered Options

- **One `check(objects)` per Domain or Module**: simplest, but every new Rule edits one function, and Rules cannot be listed, tested or cached one by one.
- **Keep the checks inside `generate()`**: nothing is written before every Module generated anyway, but checks stay mixed with Generation, stop at the first error and block caching Generation.
- **Validate the generated output** (the C files or the templates' context) on every run: it re-checks what the generator builds correctly by construction; tests cover that once.
- **Rules on ECUC parameters**, from AUTOSAR's parameter definitions: there is no ECUC model here (ADR-0002, ADR-0006), the generator reads no ARXML, and AUTOSAR's files are not ours to commit. Rules are written by hand, citing their requirement.
- **Network Rules through `rule()`, also in netsim**: netsim would re-implement the Validation engine, or `network.star` would stop failing at construction and lose each error's line.
