# Reviewable data-dict evolution for an existing Graft store

Issue: [Graft #39](https://github.com/JamesHWade/graft/issues/39).

Status: design specification and bounded public-interface conformance fixture.
No new Graft package export, schema language, expression compiler, or YAML
extension is added.

## Outcome

When a workflow updates a `data-dict` dictionary or shared vocabulary release in
an existing Graft store, reviewers get a deterministic account of what changed
and which exact artifact selections and streams depend on the earlier contract.
Earlier selections keep their exact dictionary bytes, resolved export bytes, and
qualified bindings. Corrections are recorded as explicit new review decisions
without reinterpreting or coercing earlier results.

Ownership stays divided along the existing boundaries:

- **data-dict** owns dictionary syntax, schema validation, expression type
  checking, and target translations.
- **Commons** owns detached data-source binding, analytical calculation, and
  file measures.
- **Graft** preserves immutable artifact bytes, exact dependency selections,
  explicit host decision history, and pinned vocabulary releases.
- **Host applications** (such as Tempest and Rill) own actor identity, access
  and eligibility checks, review approval policy, withdrawal, and erasure.

## Upstream inventory and conformance baseline

This design builds directly on the existing pinned upstream audits and
conformance evidence. It does not move the pinned `data-dict` revision
(`0161d460b6eb70d337028f8eddbf2f443bcb8f67`).

### Current data-dict public validation and export capabilities

At commit `0161d460b6eb70d337028f8eddbf2f443bcb8f67` (`datadict` R package
`0.1.0`, Rust CLI `data-dict 0.0.3`), audited in
[datadict ingestion research](2026-11-19-datadict-ingestion-research.md):

| Interface | What it does today | Limits relevant to evolution |
|---|---|---|
| `datadict::dd_run(c("validate-spec", path))` | Validates dictionary YAML syntax, types, constraints, foreign-key relationships, and expressions. | Does not read or validate source data; reports warnings/errors as CLI output without a content digest. |
| `datadict::dd_run(c("export-spec", path))` | Runs `validate-spec` and emits one JSON document (`$version: "0.1.0"`) containing resolved tables, columns, implied constraints, `display`, `references`, `referenced_by`, table/column assertions, definitions, target translations, relationships, and glossary. | Early preview (`0.0.3`) with no stability guarantee for future `export-spec` JSON shape. Collapses scalar/aggregate into `kind = "metric"` and row/mixed into `kind = "derived"`. Translations keep sibling definitions as bare names. Prose fields render Markdown to HTML. |
| `datadict::dd_run(c("export-data", path))` | Profiles Parquet sources alongside `export-spec` (`rows`, column `profile`). | Profiling is explicitly not data-value validation; partial output can succeed when sources are unreadable or fail value rules. |
| `datadict::dd_validate_data()` / `validate-data --json` | Validates data values and writes an HTML or JSON report (`$version: "0.1.0"`). | Separate from `export-spec`; report metadata omits input dictionary and data SHA-256 digests. |
| `datadict::dd_run(c("translate", "--target", ...))` | Emits bare expressions for `SQL(duckdb)`, `R(tidyverse)`, `R(base)`, `R(data.table)`, `Python(polars)`, and opt-in `SQL(data-dict)`. | `SQL(ANSI)`, `SQL(postgres)`, and `Python(pandas)` are unimplemented at this pin. Bare code strings carry per-target caveats and are not proof of backend execution. |

### Prior conformance evidence (#60, #61, #65, #123)

- **#60 ([vocabulary experiment](2026-09-16-vocabulary-experiment.md))**:
  Established a bounded publisher validating `graft-bindings/1` and
  `graft-vocabulary/1` against resolved `data-dict export-spec` output without
  YAML parsing or ontology reasoning. Demonstrated offline replay of v1 after
  publishing v2, rejection of stale/ambiguous bindings, and preservation of
  qualified assertions (status, negation, scope, time, source).
- **#61 ([semantic compatibility](2026-09-16-semantic-compatibility.md))**:
  Established that `data-dict` and Commons consume one authored dictionary via
  independent parsers. Concrete counterexamples remain: `data-dict` accepts
  R-language expressions (`!is.na(revenue)`) that Commons rejects, and allows
  mixed-grain expressions (`SUM(revenue) + revenue`) that Commons rejects as
  grouping dimensions.
- **#65 ([resolved-export ingestion](2026-11-19-resolved-export-ingestion.md),
  PR #108)**: Confirmed the exact `export-spec` `0.1.0` struct shape, direct
  reference lists, missing grain metadata, and missing validation-at-read
  digests. Resolved-export ingestion into Commons remains a proposal, so
  dictionary evolution in Graft must not depend on an unavailable resolved
  constructor.
- **#72, #75, #123**: Exact selections (`graft_select()`,
  `graft_read_selection()`), decision journals (`graft_accept()`,
  `graft_withdraw()`, `graft_recall()`, `graft_history()`, `graft_streams()`),
  and qualified vocabulary releases (`graft_publish_vocabulary()`,
  `graft_read_vocabulary()`) are shipped in Graft's public API. PR #123
  qualified all 105 vocabulary expectations against CRAN Commons `0.2.0` and
  `data-dict` commit `0161d460b6eb70d337028f8eddbf2f443bcb8f67`.

### What Graft already retains per vocabulary release

When `graft_publish_vocabulary()` publishes a `graft-bindings/1` companion, it
stores one immutable `ArtifactSelection` whose root payload
(`graft-vocabulary-release/1`) binds exact `ArtifactRef` entries for:

- companion bindings JSON (`bindings`),
- vocabulary JSON (`vocabulary`),
- rendered Markdown context (`context`), and
- for each pinned dictionary: raw YAML bytes (`source`) and resolved export JSON
  (`export`), where `export` wraps `model` (the parsed `export-spec` JSON),
  `evidence` (`command = "validate-spec"`, `status = 0`), `package_version`,
  and `binary_sha256` (measured before and after both CLI calls).

A reader can inspect every one of those artifacts through Graft's existing
public functions (`graft_read_vocabulary()` and `graft_read()`) without the
original files or the `data-dict` binary.

## Supported behavior vs proposals

| Capability | Status | Where it lives |
|---|---|---|
| Immutable artifacts, exact selections, append-only decision streams, and offline vocabulary release reads | Supported now | Public `graft` package API (`R/`) |
| Publishing multiple dictionary/vocabulary releases into one store without mutating earlier releases | Supported now | `graft_publish_vocabulary()`, `graft_read_vocabulary()` |
| Recording reviewed corrections as explicit new decisions with predecessor checks and idempotent keys | Supported now | `graft_accept()`, `graft_history()` |
| Refusing consultation when host eligibility is `FALSE` or a stream is withdrawn | Supported now | `graft_recall()`, `graft_withdraw()` |
| Inspecting release provenance/export bytes, checking export-format drift, classifying 6 change dimensions, and reporting affected selections/streams | Proposed fixture | `inst/examples/vocabulary-evolution/evolution.R` |
| Automatic rename inference, expression semantic equivalence, implicit value coercion, or automatic store migration | Explicitly unsupported | Reported under `unsupported` |
| Production authentication, row-level access control, permanent storage erasure (Forget), and backup/restore admission | Out of scope (application/future work) | Host application policy |

## Release identification and export-format isolation

Because `data-dict` is an early preview (`0.0.3`) with no stability guarantee
for `export-spec` JSON, comparing dictionary releases by authored version labels
(`version.number`) or raw JSON diff alone is brittle. A CLI upgrade can add
fields, change rendering, or alter the export format even when no dictionary
YAML byte changed.

Each dictionary within a retained release is therefore identified by:

1. **Source identity**: exact `source_ref` (`id@revision`) and `source_sha256`
   of the retained YAML bytes.
2. **Export identity**: exact `export_ref` (`id@revision`), `export_sha256` of
   the retained export artifact, and `model_sha256` of canonicalized `model`
   JSON.
3. **Producer provenance**: `package_version`, `binary_sha256`, `evidence`, and
   optional caller-pinned `cli_revision` (for example
   `0161d460b6eb70d337028f8eddbf2f443bcb8f67`).
4. **Export format state**: observed `$version` (including explicit detection
   when `$version` is absent or changed), unknown keys outside the audited
   `0.1.0` `export.rs` schema, container shape mismatches, and presence of
   `export-data` profiling fields (`rows`, `profile`).

This produces three distinct outcomes on a producer upgrade:

- **Unchanged source, new CLI binary, identical model**: reported only under
  `build_provenance` (`producer_rebuild_unchanged_source`); `meaning_changed`
  and `format_changed` remain `FALSE`.
- **Changed, missing, or unsupported `$version` (or reshaped export / profile
  fields)**: reported under `export_format` and `unsupported`
  (`export_format_changed`). Semantic comparison for that dictionary is withheld
  so a format transition cannot masquerade as dropped tables or columns.
- **Same `$version` (`0.1.0`) with newly added unrecognized keys**: reported
  under both `export_format` (`format_unknown_keys`) and `unsupported`
  (`export_format_unknown_keys`), while known fields continue to compare cleanly.

## Six separated change dimensions

Comparing two releases (`evolution_compare_releases()`) normalizes upstream
records (sorting JSON object keys, sorting unordered sets such as column
constraint lists while preserving meaningful order such as direct column
references) and classifies changes into six separate buckets plus an explicit
`unsupported` list:

1. **`build_provenance`**: changes to `package_version`, `binary_sha256`,
   `cli_revision`, or `evidence`, annotated with whether `source_sha256`,
   `export_sha256`, and `model_sha256` changed.
2. **`export_format`**: `$version` changes or absence, unknown export-spec keys,
   container shape drift, `export-data` profile contamination, or changed model
   bytes for identical YAML source bytes.
3. **`structural`**: added/removed workflows, tables, or columns; in-place type
   changes; constraint changes (`primary_key`, `required`, `unique`,
   `foreign_key`); enum value additions/removals; `units`, `time_zone`, or
   `range` changes; `display` visibility changes (`policy_sensitive`, recording
   `tightened` vs `loosened` and always setting `grants_access = FALSE`); column
   `references` retargeting; relationship additions, removals, and cardinality
   or join changes; and nested struct `fields` changes.
4. **`metadata`**: dataset, table, column, definition, constraint, and
   relationship prose/descriptive fields (`name`, `label`, `description`,
   `details`, `todo`, `origin`, `learn_more`, `version`, `source`, `examples`,
   `value_labels`), glossary edits, and vocabulary term `definition`/`aliases`
   edits.
5. **`expression`**: table `definitions`, table `constraints`, and column
   `assertions` added, removed, or changed in normalized upstream record fields
   (`expression`, `language`, `canonical`, `fidelity`, `notes`, `kind`, `type`,
   direct `columns`, direct `definitions`, and per-target `translations`).
   Expressions are never parsed, lowered, or executed.
6. **`bindings`**: vocabulary term additions, removals, or `kind`/`domain`/`range`
   changes; qualified binding additions, removals, field retargeting, term
   changes, or qualifier changes (`scope`, `grain`, `condition`), matched by
   binding `id` and workflow so a routine dictionary release ID bump does not
   fabricate noise; and qualified assertion additions, removals, or status and
   negation edits.

### Explicit unsupported boundaries

The comparator never silently coerces or guesses across these boundaries and
emits structured records in `unsupported`:

- `expression_semantics_not_parsed`: edited or changed definitions and
  constraints are not parsed or proved semantically equivalent.
- `lossy_definition_kind_grain`: upstream `0.1.0` `kind` collapses scalar with
  aggregate (`metric`) and row with mixed grain (`derived`); grain changes
  require the proposed upstream grain contract (#65).
- `rename_not_inferred`: simultaneous column removal and addition on one table
  is never promoted to a lossless rename migration.
- `binding_retarget_not_data_equivalence`: retargeting a vocabulary binding from
  one column to another is a publisher claim, not proof that historical values
  are equivalent or join-safe.
- `implicit_coercion_unsupported`: type changes never coerce historical artifact
  bytes when reopening a store.
- `export_format_changed` / `export_format_unknown_keys`: format drift is
  isolated rather than silently mapped to structural changes.

## Application shapes demonstrated

The bundled fixture (`inst/examples/vocabulary-evolution/`) exercises two
independent application shapes side by side in one Graft store:

- **Tempest evidence shape (`tempest-evidence`)**: `source`, `claim`, and
  `claim_evidence` tables in v1; adds `source_revision`, optional
  `claim.review_notes`, enum value `archived` on `claim.status`; renames
  `claim_evidence.excerpt` to `evidence_excerpt` (with matching vocabulary
  binding retarget); changes `claim_evidence.page_number` from `number(ordinal)`
  to `string`; loosens `source.access_notes` by removing `display: restricted`;
  edits `claim$high_confidence` (`confidence >= 0.8` -> `confidence >= 0.9`) and
  the `claim` table constraint; and retargets `claim_evidence.source_id` from
  `source.id` to `source_revision.id`.
- **Rill interpretation and preference shape (`rill-reader`)**:
  `document_anchor`, `interpretation`, and `reader_preference` tables in v1;
  adds `document_snapshot` and optional `reader_preference.updated_note`;
  tightens `interpretation.summary` by adding `display: restricted`; changes
  `interpretation.confidence_score` from `number` to `enum`
  (`[low, medium, high]`); edits `interpretation$tentative`
  (`stance = 'hypothesis'` -> `stance = 'hypothesis' OR stance = 'critique'`);
  retargets `interpretation.anchor_id` from `document_anchor.id` to
  `document_snapshot.id`; and updates the qualified binding `condition` from
  `live-anchor` to `pinned-snapshot`.

## Affected selections, preservation, and policy boundary

`evolution_affected_selections()` uses only `graft_streams()` and
`graft_read_selection()` (decision and selection reference metadata, never
loading artifact payload bytes or bypassing `graft_recall()`):

- Selections whose dependency closure contains the old vocabulary release root
  match all workflows in that release. Selections pinned directly to one
  workflow's dictionary `source`/`export` artifacts (such as the Rill
  preference stream) match only that workflow and stay unaffected when a
  different workflow changes.
- Independent streams with no dependency on the old release report
  `disposition = "unaffected"`.
- Publishing v2 never modifies v1 bytes, never coerces v1 artifact payloads, and
  never records an automatic acceptance. Reopening the store offline resolves
  the exact v1 artifacts, v1 dictionary YAML, v1 resolved exports, and v1
  bindings byte-for-byte.
- A reviewed Tempest v2 correction is recorded as a new `graft_accept()`
  requiring `expected = tempest_v1_decision` and a fresh request key. Both the
  v1 and v2 selections remain inspectable via `graft_history()`.
- Loosening `display: restricted` in v2 sets `grants_access = FALSE` and cannot
  make `graft_recall(..., eligible = FALSE)` succeed.
- Withdrawn streams report `disposition = "withdrawn_historical_only"` and
  `current_consultation_eligible = FALSE`; `graft_recall()` continues to return
  status `"withdrawn"` with no content.
- Host-owned forgotten or denied stream policies are checked before reading
  selections (`host_forgotten_excluded` / `host_denied_excluded`), leaving
  erasure and access policy strictly inside the host application. Permanent
  storage Forget and backup/restore admission remain outside this design.

## Verification plan

- `tests/testthat/test-vocabulary-evolution.R`: bounded public-interface tests
  covering offline recorded-export parity with `graft_publish_vocabulary()`,
  all Tempest and Rill evolution cases, CLI upgrade vs export-format isolation,
  store reopen without coercion/acceptance, reviewed correction preserving v1
  history, workflow-scoped affected selection reporting, host policy/withdrawal
  boundaries, normalization determinism, and a live pinned `data-dict` CLI test
  exercised in `.github/workflows/vocabulary.yaml`.
- `vignettes/dictionary-evolution.Rmd`: runnable article demonstrating the full
  workflow against a live local Graft store, clearly distinguishing supported
  Graft APIs from proposed evolution helpers.
