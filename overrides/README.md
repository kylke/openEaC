# Overrides

Shadowed copies of Upstream files, used only when an Upstream file blocks us and
cannot be worked around from our own tree (see `adr/0001-upstream-is-read-only.md`).

- Headers go in `overrides/include/`, which comes first on the OS include path.
- Every override is listed below with the reason, so it can be reported upstream
  and deleted once fixed. Overrides keep Upstream's license (LGPL-2.1 with exception).

| File | Upstream revision | Reason |
|------|-------------------|--------|
| _none_ | | |
