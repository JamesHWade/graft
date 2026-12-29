# Reviewable data-dict evolution fixture

Self-contained public-interface fixture for [Graft #39](https://github.com/JamesHWade/graft/issues/39).
Read [the design specification](../../../specs/2026-12-29-datadict-evolution.md)
for the upstream `data-dict` inventory, conformance summary, and ownership
boundary.

These functions are proposed host-side evolution helpers built solely on Graft's
public API (`graft_store()`, `graft_publish_vocabulary()`,
`graft_read_vocabulary()`, `graft_save()`, `graft_read()`, `graft_select()`,
`graft_read_selection()`, `graft_accept()`, `graft_withdraw()`,
`graft_recall()`, `graft_history()`, and `graft_streams()`). They are not
exported Graft functions, and they add no schema language, expression parser,
compiler, or YAML extension.

## Files

- `v1/`: Initial `graft-bindings/1`, `graft-vocabulary/1`, `tempest-evidence.yaml`,
  `rill-reader.yaml`, and offline `recorded-exports.json`.
- `v2/`: Revised contracts demonstrating additive fields, field rename plus
  binding retargeting, in-place type changes, restricted-display loosening and
  tightening, definition and constraint edits, changed table references,
  metadata edits, and qualified binding/assertion changes.
- `evolution.R`: Release inspection, export-format checking, normalized record
  comparison, affected-selection impact reporting, and the Tempest/Rill store
  scenario helper.

## Modes

- **Live CLI mode** (`mode = "live"`): Runs `graft::graft_publish_vocabulary()`
  against the pinned `data-dict` CLI (`0161d460b6eb70d337028f8eddbf2f443bcb8f67`).
- **Recorded fixture mode** (`mode = "recorded"`): Uses `recorded-exports.json`
  with public `graft::graft_save()`, `graft::graft_select()`, and
  `graft::graft_read_vocabulary()` when the Rust `data-dict` binary is absent.
  Recorded mode labels itself `"recorded-fixture"` and uses a synthetic fixture
  binary digest so it is never confused with a live CLI build.
