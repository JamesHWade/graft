# Review data-dict evolution across an existing store

When a workflow revises a `data-dict` dictionary or shared vocabulary,
existing artifact selections in a Graft store should stay readable under
the exact contract that produced them. Reviewers still need a clear
account of what changed, which selections depend on the earlier release,
and what requires a new decision.

This article walks through a runnable local example that combines two
application shapes in one store: a Tempest evidence shape (`source`,
`claim`, `claim_evidence`) and a Rill interpretation and preference
shape (`document_anchor`, `interpretation`, `reader_preference`).

## Supported Graft behavior vs proposed helpers

Graft’s exported API preserves bytes, selections, decisions, and pinned
vocabulary releases. The evolution comparator and impact reporter used
below live in the self-contained fixture at
`inst/examples/vocabulary-evolution/evolution.R`; they are proposed
host-side helpers built strictly on Graft’s public API, not package
exports.

| Capability | Status | Owner |
|----|----|----|
| Save immutable artifacts, exact dependency selections, and append-only decision streams | Supported now | `graft` ([`graft_save()`](https://jameshwade.github.io/graft/reference/graft_save.md), [`graft_select()`](https://jameshwade.github.io/graft/reference/graft_select.md), [`graft_accept()`](https://jameshwade.github.io/graft/reference/graft_accept.md), [`graft_withdraw()`](https://jameshwade.github.io/graft/reference/graft_withdraw.md), [`graft_recall()`](https://jameshwade.github.io/graft/reference/graft_recall.md), [`graft_history()`](https://jameshwade.github.io/graft/reference/graft_history.md), [`graft_streams()`](https://jameshwade.github.io/graft/reference/graft_streams.md)) |
| Publish and reopen pinned `data-dict` vocabulary releases offline | Supported now | `graft` ([`graft_publish_vocabulary()`](https://jameshwade.github.io/graft/reference/graft_publish_vocabulary.md), [`graft_read_vocabulary()`](https://jameshwade.github.io/graft/reference/graft_read_vocabulary.md)) |
| Schema validation, `export-spec` JSON, and expression type checking | Supported upstream | `data-dict` (pinned revision `0161d460b6eb70d337028f8eddbf2f443bcb8f67`) |
| Compare retained releases across six change dimensions and report affected selections | Proposed fixture | `inst/examples/vocabulary-evolution/evolution.R` |
| Actor authentication, access eligibility, approval policy, and permanent erasure | Application-owned | Host application |

## Seed an existing store and publish a revised release

The fixture helper uses the live `data-dict` CLI when `datadict` and its
binary are available. When the binary is absent, it runs in
`"recorded-fixture"` mode against recorded `export-spec` `0.1.0` JSON
using only public
[`graft_save()`](https://jameshwade.github.io/graft/reference/graft_save.md),
[`graft_select()`](https://jameshwade.github.io/graft/reference/graft_select.md),
and
[`graft_read_vocabulary()`](https://jameshwade.github.io/graft/reference/graft_read_vocabulary.md)
calls, and labels that mode explicitly.

``` r

library(graft)
#> 
#> Attaching package: 'graft'
#> The following object is masked from 'package:base':
#> 
#>     Recall

fixture_root <- system.file(
  "examples",
  "vocabulary-evolution",
  package = "graft",
  mustWork = TRUE
)
helpers <- new.env(parent = baseenv())
sys.source(file.path(fixture_root, "evolution.R"), envir = helpers)

store_path <- tempfile("graft-evolution-")
scenario <- helpers$evolution_seed_application_store(
  store_path,
  fixture_root,
  mode = "auto"
)
scenario$mode
#> [1] "recorded-fixture"
```

The store now holds two vocabulary releases (`v1` and `v2`) and five
streams:

- `tempest:pilot`: accepted Tempest report, claim, evidence, and source
  bound to `v1`.
- `rill:interpretation:doc-1`: accepted Rill interpretation and anchor
  bound to `v1`.
- `rill:preference:tone`: accepted Rill reader preference bound
  specifically to the `rill-reader` `v1` dictionary artifacts.
- `rill:interpretation:withdrawn`: a Rill stream accepted under `v1` and
  later withdrawn.
- `project:general-note`: an independent note with no dependency on
  `v1`.

Publishing `v2` neither coerces earlier artifacts nor records a new
decision.

## Classify changes without parsing expressions

`evolution_compare_releases()` re-reads both releases through
[`graft_read_vocabulary()`](https://jameshwade.github.io/graft/reference/graft_read_vocabulary.md)
and
[`graft_read()`](https://jameshwade.github.io/graft/reference/graft_read.md),
normalizes the upstream `export-spec` records and `graft-bindings/1`
records, and separates changes into six dimensions plus an explicit
`unsupported` list.

``` r

cmp <- helpers$evolution_compare_releases(
  scenario$store,
  scenario$v1,
  scenario$v2,
  from_cli_revision = scenario$v1_cli_revision,
  to_cli_revision = scenario$v2_cli_revision
)

as.data.frame(cmp$summary)
#>   build_provenance export_format structural metadata expression bindings
#> 1                0             0         19       22          3        5
#>   unsupported provenance_changed format_changed meaning_changed review_required
#> 1           9              FALSE          FALSE            TRUE            TRUE
```

Both releases used the same pinned CLI provenance and `export-spec`
`0.1.0` format, so `build_provenance` and `export_format` are zero.
Structural, metadata, expression, and binding changes stay separate:

``` r

changes <- helpers$evolution_change_table(cmp)
changes[changes$dimension != "metadata", ]
#>     dimension          workflow                                kind
#> 1  structural       rill-reader                         table_added
#> 2  structural       rill-reader            column_reference_changed
#> 3  structural       rill-reader                 column_type_changed
#> 4  structural       rill-reader              column_display_changed
#> 5  structural       rill-reader                        column_added
#> 6  structural       rill-reader                  relationship_added
#> 7  structural       rill-reader                  relationship_added
#> 8  structural       rill-reader                relationship_removed
#> 9  structural  tempest-evidence                         table_added
#> 10 structural  tempest-evidence                        column_added
#> 11 structural  tempest-evidence          column_enum_values_changed
#> 12 structural  tempest-evidence                        column_added
#> 13 structural  tempest-evidence                      column_removed
#> 14 structural  tempest-evidence                 column_type_changed
#> 15 structural  tempest-evidence            column_reference_changed
#> 16 structural  tempest-evidence              column_display_changed
#> 17 structural  tempest-evidence                  relationship_added
#> 18 structural  tempest-evidence                  relationship_added
#> 19 structural  tempest-evidence                relationship_removed
#> 42 expression       rill-reader                  definition_changed
#> 43 expression  tempest-evidence table_constraint_expression_changed
#> 44 expression  tempest-evidence                  definition_changed
#> 45   bindings       rill-reader           binding_qualifier_changed
#> 46   bindings       rill-reader           binding_qualifier_changed
#> 47   bindings       rill-reader           binding_qualifier_changed
#> 48   bindings  tempest-evidence                  binding_retargeted
#> 49   bindings shared-vocabulary                     assertion_added
#>                                            target    compatibility
#> 1                               document_snapshot         additive
#> 2                        interpretation.anchor_id         breaking
#> 3                 interpretation.confidence_score         breaking
#> 4                          interpretation.summary policy_sensitive
#> 5                  reader_preference.updated_note         additive
#> 6  document_snapshot.anchor_id=document_anchor.id  review_required
#> 7   interpretation.anchor_id=document_snapshot.id  review_required
#> 8     interpretation.anchor_id=document_anchor.id         breaking
#> 9                                 source_revision         additive
#> 10                             claim.review_notes         additive
#> 11                                   claim.status         additive
#> 12                claim_evidence.evidence_excerpt         breaking
#> 13                         claim_evidence.excerpt         breaking
#> 14                     claim_evidence.page_number         breaking
#> 15                       claim_evidence.source_id         breaking
#> 16                            source.access_notes policy_sensitive
#> 17    claim_evidence.source_id=source_revision.id  review_required
#> 18            source_revision.source_id=source.id  review_required
#> 19             claim_evidence.source_id=source.id         breaking
#> 42                       interpretation$tentative  review_required
#> 43                                          claim  review_required
#> 44                          claim$high_confidence  review_required
#> 45           rill:interpretation-anchors-document  review_required
#> 46                     rill:interpretation:anchor  review_required
#> 47                         rill:interpretation:id  review_required
#> 48                       tempest:evidence:excerpt  review_required
#> 49                            assertion:tempest:2  review_required
```

The table above highlights four review boundaries:

- `claim.review_notes`, the new `"archived"` value on `claim.status`,
  `reader_preference.updated_note`, `source_revision`, and
  `document_snapshot` are `additive`. In-place type changes
  (`claim_evidence.page_number` from `number(ordinal)` to `string`;
  `interpretation.confidence_score` from `number` to `enum`) and
  retargeted foreign keys (`claim_evidence.source_id`,
  `interpretation.anchor_id`) are `breaking`.
- `claim_evidence.excerpt` -\> `evidence_excerpt` appears as a breaking
  removal plus a breaking required addition under `structural`, and as a
  `binding_retargeted` record under `bindings`. The comparator never
  infers a lossless rename.
- Removing `display: restricted` from `source.access_notes`
  (`direction = "loosened"`) and adding it to `interpretation.summary`
  (`direction = "tightened"`) are both marked `policy_sensitive` with
  `grants_access = FALSE`.
- Edits to `claim$high_confidence` (`confidence >= 0.8` -\>
  `confidence >= 0.9`), `interpretation$tentative`, and the `claim`
  table constraint are recorded under `expression` without parsing SQL
  or claiming semantic equivalence.

Every comparison boundary that Graft refuses to guess appears explicitly
in `unsupported`:

``` r

unique(vapply(cmp$unsupported, \(x) x$code, character(1)))
#> [1] "implicit_coercion_unsupported"        
#> [2] "expression_semantics_not_parsed"      
#> [3] "lossy_definition_kind_grain"          
#> [4] "rename_not_inferred"                  
#> [5] "binding_retarget_not_data_equivalence"
```

## Separate CLI upgrades and export-format drift from meaning

`data-dict` is an early preview (`0.0.3`), so a CLI upgrade can change
the executable digest or `export-spec` JSON shape even when no
dictionary YAML byte changed. Identifying each dictionary by its
retained source bytes, retained export bytes, binary digest, and pinned
CLI revision keeps those cases distinct.

``` r

v1_dir <- file.path(fixture_root, "v1")
rebuilt <- helpers$evolution_publish_release(
  scenario$store,
  v1_dir,
  mode = "recorded",
  package_version = "0.2.0",
  binary_sha256 = strrep("2", 64L),
  cli_revision = "preview-upgrade-example"
)
cmp_rebuild <- helpers$evolution_compare_releases(
  scenario$store,
  scenario$v1,
  rebuilt$release,
  from_cli_revision = scenario$v1_cli_revision,
  to_cli_revision = rebuilt$cli_revision
)
as.data.frame(cmp_rebuild$summary)
#>   build_provenance export_format structural metadata expression bindings
#> 1                2             0          0        0          0        0
#>   unsupported provenance_changed format_changed meaning_changed review_required
#> 1           0               TRUE          FALSE           FALSE           FALSE
```

When the YAML source and resolved model stay identical, only
`build_provenance` changes (`meaning_changed = FALSE`). If a future CLI
changes `$version`, omits `$version`, or adds unrecognized keys,
`export_format` and `unsupported` isolate that format drift rather than
reporting false column removals.

## Report affected selections and respect host policy

`evolution_affected_selections()` reads stream heads with
[`graft_streams()`](https://jameshwade.github.io/graft/reference/graft_streams.md)
and selection closures with
[`graft_read_selection()`](https://jameshwade.github.io/graft/reference/graft_read_selection.md).
It inspects artifact references only; it never calls
[`graft_recall()`](https://jameshwade.github.io/graft/reference/graft_recall.md)
or reads payload bytes on denied or forgotten streams.

``` r

affected <- helpers$evolution_affected_selections(scenario$store, cmp)
helpers$evolution_impact_table(affected)
#>                                  entry   action
#> 1          stream:project:general-note   accept
#> 2     stream:rill:interpretation:doc-1   accept
#> 3 stream:rill:interpretation:withdrawn withdraw
#> 4          stream:rill:preference:tone   accept
#> 5                 stream:tempest:pilot   accept
#>                                          workflows
#> 1                                                 
#> 2 rill-reader, shared-vocabulary, tempest-evidence
#> 3 rill-reader, shared-vocabulary, tempest-evidence
#> 4                                      rill-reader
#> 5 rill-reader, shared-vocabulary, tempest-evidence
#>                                   categories               disposition
#> 1                                                           unaffected
#> 2 structural, metadata, expression, bindings           review_required
#> 3 structural, metadata, expression, bindings withdrawn_historical_only
#> 4 structural, metadata, expression, bindings           review_required
#> 5 structural, metadata, expression, bindings           review_required
```

The table separates active, workflow-scoped, withdrawn, and unaffected
streams:

- `tempest:pilot` and `rill:interpretation:doc-1` depend on the `v1`
  release root and require review.
- `rill:preference:tone` depends directly on the `rill-reader` `v1`
  dictionary artifacts, so it is scoped only to `rill-reader`.
- `rill:interpretation:withdrawn` is reported as
  `withdrawn_historical_only` with
  `current_consultation_eligible = FALSE`.
- `project:general-note` does not depend on `v1` and remains
  `unaffected`.

A dictionary change never grants access or resurrects forgotten or
withdrawn content. Even though `v2` removed `display: restricted` from
Tempest’s `source.access_notes`, host ineligibility still blocks
[`graft_recall()`](https://jameshwade.github.io/graft/reference/graft_recall.md),
and the withdrawn Rill stream stays withdrawn:

``` r

reopened <- graft_store(store_path)

tryCatch(
  graft_recall(
    reopened,
    stream = "tempest:pilot",
    purpose = "research-evidence",
    eligible = FALSE
  ),
  graft_ineligible_error = function(e) conditionMessage(e)
)
#> [1] "Current consultation requires an explicit TRUE host eligibility decision."

graft_recall(
  reopened,
  stream = "rill:interpretation:withdrawn",
  purpose = "reader-context",
  eligible = TRUE
)@status
#> [1] "withdrawn"
```

Host applications can also pass their own exclusion policy for denied or
forgotten streams before selection inspection:

``` r

filtered <- helpers$evolution_affected_selections(
  reopened,
  cmp,
  policy = list(forgotten_streams = "rill:interpretation:doc-1")
)
helpers$evolution_impact_table(filtered)
#>                                  entry   action
#> 1          stream:project:general-note   accept
#> 2     stream:rill:interpretation:doc-1   accept
#> 3 stream:rill:interpretation:withdrawn withdraw
#> 4          stream:rill:preference:tone   accept
#> 5                 stream:tempest:pilot   accept
#>                                          workflows
#> 1                                                 
#> 2                                                 
#> 3 rill-reader, shared-vocabulary, tempest-evidence
#> 4                                      rill-reader
#> 5 rill-reader, shared-vocabulary, tempest-evidence
#>                                   categories               disposition
#> 1                                                           unaffected
#> 2                                              host_forgotten_excluded
#> 3 structural, metadata, expression, bindings withdrawn_historical_only
#> 4 structural, metadata, expression, bindings           review_required
#> 5 structural, metadata, expression, bindings           review_required
```

This demonstrates host-side policy exclusion only; permanent storage
erasure and backup admission remain separate application and operational
concerns.

## Record a reviewed correction without reinterpreting v1

Reopening the store keeps the original `v1` vocabulary release and
earlier Tempest and Rill records byte-for-byte intact. Moving
`tempest:pilot` onto `v2` requires saving the revised artifacts and
recording a new
[`graft_accept()`](https://jameshwade.github.io/graft/reference/graft_accept.md)
with `expected = scenario$decisions$tempest_v1`:

``` r

correction <- helpers$evolution_record_reviewed_correction(scenario)
history <- graft_history(reopened, "tempest:pilot")
vapply(history, \(d) paste0(d@sequence, ": ", d@key, " (", d@action, ")"), character(1))
#> [1] "1: tempest-pilot-v1 (accept)" "2: tempest-pilot-v2 (accept)"

# Current consultation returns the reviewed v2 correction.
graft_recall(
  reopened,
  stream = "tempest:pilot",
  purpose = "research-evidence",
  eligible = TRUE
)@roots[[1L]]@data
#> [1] "Corrected pilot recovery is 62% (claim:001, confidence 0.92 under dictionary v2)."

# Earlier v1 selection and vocabulary release remain unchanged and inspectable.
old_selection <- graft_read_selection(reopened, history[[1L]]@selection)
graft_read(reopened, old_selection@roots[[1L]])@data
#> [1] "Pilot recovery reached 82% (claim:001, confidence 0.85, high_confidence under v1)."
graft_read_vocabulary(reopened, scenario$v1)@bindings$release
#> [1] "urn:example:evolution:bindings:v1"

unlink(store_path, recursive = TRUE)
```
