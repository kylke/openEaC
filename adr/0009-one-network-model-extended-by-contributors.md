---
status: accepted, amends ADR-0008
---

# One network model, extended by Contributors

The vehicle maker (OEM) delivers the Network Description of a vehicle network; each supplier must use it unchanged, yet needs to add to it: a timeout on a Signal it receives, a Frame of its own for calibration, a Receiver the OEM did not list. AUTOSAR spreads this over three models in two different ARXML schemas (System Description, ECU Extract, ECU Configuration), each derived from the one before. Here there is **one model**: the OEM's Network Description and the **Network Extensions** of each **Contributor** (OEM, suppliers) are Starlark values of the same shape, built with the same `network.star`, and every reader (Config Generator, Network Simulator) reads the last one of a chain.

## Decisions

- **AUTOSAR-shaped, not DBC-shaped.** The model follows the concepts of the AUTOSAR System Description, under short names mapped in `GLOSSARY.md`: bus, ECU, **Frame** (bus, CAN id, length), **PDU** (transmission mode, carries Signals or opaque bytes) placed in a Frame, **Signal** placed in a PDU, with an optional conversion to a physical value (linear or named values). Facts that belong to one ECU sit on its **Sender** or **Receiver** (a Receiver's timeout), not on the Signal. In language 1 a Frame carries exactly one PDU, which spans it (several PDUs in a Frame need IpduM); `frame(signals = ...)` is the shortcut for a PDU named like its Frame. A Frame sits on one bus with one id; gateways (AUTOSAR's frame triggerings and system signals) come with a later language version.
- **No free attributes.** A Contributor sets only the fields that `network.star` defines. A new kind of fact is a change to `network.star` and a new language version; `network(language = 1, ...)` names the version a file targets, and `network.star` refuses versions it does not know.
- **Extensions are values.** `extend(BASE, contributor = "...", ecus = [...], ...)` is pure Starlark in `network.star`: it returns a new value and leaves `BASE` (frozen once loaded) untouched. Extensions chain, any number deep. Only the merged value carries the extensions, so it must be computed by plain Starlark rather than by the Config Generator: every reader sees the same model.
- **Add, fill in, never override.** An extension may add objects and set a field still unset; a field is set once, by whichever layer sets it first. There is no rule on what the OEM must provide: anything from a minimum to everything (a tool may check a minimum later). `extend()` fails on a field already set, an unknown name, a clashing name or CAN id, and checks the whole value it returns, so an error points at the extension that caused it. Every value is complete: a field left unset holds its default (defined once, in `network.star`) and is listed in the object's `unset`, so readers need no step of their own; `origin` and `filled` record which Contributor created the object and set each later field.
- **Contributors claim their ECUs.** An extension claims ECUs (`ecus = ["Door"]`), each claimed once per chain; it may fill unset fields only on their Senders and Receivers, add them as Receivers of existing Signals, add Frames, PDUs and Signals they send, and add new ECUs and buses it then owns. Bus fields left unset can be set by any Contributor (a bus belongs to no ECU). It never adds to an object of another Contributor (no Signal in the free bits of an OEM PDU). Each fact records its Contributor.
- **The network holds network facts; the Config Source holds the ECU's software.** Callback names (`notify`, `timeout_notify`) and the ECU's own reaction (`on_timeout`) stay in `config.star`, which refers to the model by name; two Applications implementing the same ECU can differ there.
- **OEM deliveries are checked.** An OEM's files live in their own directory (`testbed/networks/oem/`) with a `delivery.toml` (delivery name, SHA-256 of each file). `tools/check-deliveries` (the `network-deliveries-up-to-date` test) fails when a file differs from it or is not listed, and when a Starlark file loads an unlisted file from that directory; `--record` writes the manifest when a new delivery comes in. A Contributor's extension lives in `testbed/networks/<contributor>/`, since several Applications may implement the same ECU.
- **Not now:** combining parallel chains (two suppliers extending the same Network Description, tested together).

## Considered Options

- **Extensions declared to the Config Generator** (`receive(...)`, `frame_extra(...)`): only the Config Generator would see the merged model, every other tool would reimplement the merge (the reason ADR-0008 made the network a value).
- **Free attributes** (DBC's `BA_`): any party could add anything, but nothing would read or check them.
- **AUTOSAR parameter names as fields** (`ComTimeout`): contradicts ADR-0006; one network fact feeds several Modules' parameters.
- **The OEM assigns ECUs to Contributors**: needs the supplier's name in the OEM delivery.
