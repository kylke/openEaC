---
status: accepted, amends ADR-0003; amended: Domains and Module Generators may load shared Starlark from `domains/`; amended by ADR-0012: conditions are Rules, checked in a Validation before Generation
---

# Domains and Module Generators, in Starlark

Adding a Module must not change the Config Generator, and one declaration in a Config Source (a Frame, a Signal, a Pdu) can feed several Modules. So the Config Generator (`generator/`) is generic: it knows no Module and defines no Config Source built-in. It runs, in order:

1. the **Domains** (`domains/<name>/domain.star`): they define the Config Source built-ins (`task`, `alarm`, `frame`, `signal`, `target`…), record the declared objects with their file and line, and check the rules between those objects. Every Domain is available to every Config Source. (The Network Description is the exception: its built-ins are plain Starlark that returns a value, which `implements` declares; ADR-0008);
2. the Target Description and the Config Source;
3. the **Module Generator** of each Module the Application uses (`modules/<Name>/generator/module.star`): it reads the Domain objects it needs, checks its own Module's limits and the names it adds itself, assigns its own handle ids by name, and its `generate()` returns the files to write (output name → template and context). A Module Generator may `load()` another Module Generator only if `module.toml` declares that dependency (e.g. Com and CanIf reading the Frame ids PduR assigns), and may ask which configured Modules the Application uses (`modules()`) to derive a setting (e.g. Det forwarding to Dlt).

The Config Generator then renders the templates into `generated/config/<Module>/` of the Application and owns that directory as a whole (write, or `--check`).

Domain and Module Generator logic, checks and their tests (`tests/*.star`) are written in Starlark so they live with their Domain or Module.

Domains and Module Generators may `load("//domains/<path>.star", ...)`: Starlark a Domain shares, such as the defaults of its built-ins and the accessor that applies them, or the network model's `signal_bits`, so that a rule or a default is written once instead of copied into every reader. The Config Generator still knows no Domain by name: it only knows `domains/` as a directory, as it does to find the Domains, and evaluates each such file once. A Domain loads under a `_` name (`load(..., _DEFAULTS = "DEFAULTS")`): every public name of a `domain.star`, loaded ones included, is a Config Source built-in. Only a file that defines no built-in is meant to be loaded; Module Generators still load each other only through `@<Module>` and their `depends`.

## Considered Options

- **Built-ins and logic in Rust inside the generator** (what ADR-0003 first produced): type-checked, but every new Module changes and rebuilds the generator.
- **Modules as Rust crates compiled into the generator**: same drawback, and ties Modules to the generator's build.
- **Built-ins owned by a Module**: fails as soon as one declaration feeds several Modules (Com, PduR, CanIf).
- **Modules exchanging results through shared state**: order-dependent and harder to test than calling a declared dependency.
