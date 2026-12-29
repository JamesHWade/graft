test_that("evolution fixtures match sibling digests and recorded publication matches graft_publish_vocabulary()", {
  helpers <- evolution_load_helpers()
  root <- evolution_fixture_dir()

  for (version in c("v1", "v2")) {
    dir <- file.path(root, version)
    bindings <- jsonlite::read_json(file.path(dir, "bindings.json"))
    expect_identical(
      digest::digest(
        file = file.path(dir, bindings$vocabulary$path),
        algo = "sha256"
      ),
      bindings$vocabulary$sha256
    )
    for (d in bindings$dictionaries) {
      expect_identical(
        digest::digest(file = file.path(dir, d$path), algo = "sha256"),
        d$sha256
      )
    }
  }

  v1_dir <- evolution_copy_release_dir("v1")
  recorded_meta <- jsonlite::read_json(
    file.path(v1_dir, "recorded-exports.json"),
    simplifyVector = FALSE
  )
  store_recorded <- graft_store(withr::local_tempdir(), create = TRUE)
  pub_recorded <- helpers$evolution_publish_release(
    store_recorded,
    v1_dir,
    mode = "recorded"
  )

  store_public <- graft_store(withr::local_tempdir(), create = TRUE)
  local_mocked_bindings(vocabulary_read_dictionary = function(bytes) {
    sha <- digest::digest(bytes, algo = "sha256", serialize = FALSE)
    b <- jsonlite::read_json(file.path(v1_dir, "bindings.json"))
    hit <- Filter(\(d) identical(d$sha256, sha), b$dictionaries)[[1L]]
    list(
      model = recorded_meta$dictionaries[[hit$id]],
      evidence = list(command = "validate-spec", status = 0L),
      package_version = recorded_meta$package_version,
      binary_sha256 = recorded_meta$binary_sha256
    )
  })
  pub_public <- graft_publish_vocabulary(
    store_public,
    file.path(v1_dir, "bindings.json")
  )

  expect_s7_class(pub_recorded$release, VocabularyRelease)
  expect_identical(pub_recorded$mode, "recorded-fixture")
  expect_identical(pub_recorded$release@selection@id, pub_public@selection@id)
  expect_identical(pub_recorded$release, pub_public)

  # Live mode leaves `cli_revision` unknown (NULL) unless explicitly supplied.
  pub_live_unverified <- helpers$evolution_publish_release(
    store_public,
    v1_dir,
    mode = "live"
  )
  expect_identical(pub_live_unverified$mode, "live-cli")
  expect_null(pub_live_unverified$cli_revision)
  pub_live_verified <- helpers$evolution_publish_release(
    store_public,
    v1_dir,
    mode = "live",
    cli_revision = helpers$EVOLUTION_PINNED_CLI_REVISION
  )
  expect_identical(
    pub_live_verified$cli_revision,
    helpers$EVOLUTION_PINNED_CLI_REVISION
  )
})

test_that("Tempest evidence evolution classifies structural, display, expression, reference, and metadata changes separately", {
  helpers <- evolution_load_helpers()
  scenario <- helpers$evolution_seed_application_store(
    withr::local_tempdir(),
    evolution_fixture_dir(),
    mode = "recorded"
  )
  cmp <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    scenario$v2,
    from_cli_revision = scenario$v1_cli_revision,
    to_cli_revision = scenario$v2_cli_revision
  )

  expect_identical(cmp$status, "proposed")
  expect_length(cmp$build_provenance, 0L)
  expect_length(cmp$export_format, 0L)
  expect_identical(cmp$summary$meaning_changed, TRUE)
  expect_identical(cmp$summary$review_required, TRUE)

  tempest_struct <- Filter(
    \(x) identical(x$workflow, "tempest-evidence"),
    cmp$structural
  )
  find_item <- function(items, kind, target) {
    hits <- Filter(
      \(x) identical(x$kind, kind) && identical(x$target, target),
      items
    )
    expect_length(hits, 1L)
    hits[[1L]]
  }

  # Additive table, optional field, and enum value.
  expect_identical(
    find_item(tempest_struct, "table_added", "source_revision")$compatibility,
    "additive"
  )
  expect_identical(
    find_item(
      tempest_struct,
      "column_added",
      "claim.review_notes"
    )$compatibility,
    "additive"
  )
  status_change <- find_item(
    tempest_struct,
    "column_enum_values_changed",
    "claim.status"
  )
  expect_identical(status_change$compatibility, "additive")
  expect_identical(status_change$added, "archived")
  expect_length(status_change$removed, 0L)

  # Rename reported as removal + addition + binding retarget, never silently inferred.
  expect_identical(
    find_item(
      tempest_struct,
      "column_removed",
      "claim_evidence.excerpt"
    )$compatibility,
    "breaking"
  )
  expect_identical(
    find_item(
      tempest_struct,
      "column_added",
      "claim_evidence.evidence_excerpt"
    )$compatibility,
    "breaking"
  )

  # In-place type change.
  page_type <- find_item(
    tempest_struct,
    "column_type_changed",
    "claim_evidence.page_number"
  )
  expect_identical(page_type$compatibility, "breaking")
  expect_identical(page_type$from, "number(ordinal)")
  expect_identical(page_type$to, "string")

  # Restricted-display loosening is policy-sensitive and never grants access.
  display_change <- find_item(
    tempest_struct,
    "column_display_changed",
    "source.access_notes"
  )
  expect_identical(display_change$compatibility, "policy_sensitive")
  expect_identical(display_change$direction, "loosened")
  expect_identical(display_change$grants_access, FALSE)

  # Changed foreign-key reference and relationships.
  ref_change <- find_item(
    tempest_struct,
    "column_reference_changed",
    "claim_evidence.source_id"
  )
  expect_identical(ref_change$from, list(table = "source", column = "id"))
  expect_identical(
    ref_change$to,
    list(table = "source_revision", column = "id")
  )
  expect_identical(
    find_item(
      tempest_struct,
      "relationship_removed",
      "claim_evidence.source_id=source.id"
    )$compatibility,
    "breaking"
  )
  expect_identical(
    find_item(
      tempest_struct,
      "relationship_added",
      "claim_evidence.source_id=source_revision.id"
    )$compatibility,
    "review_required"
  )

  # Definition and constraint edits live in expression without parsing expressions.
  tempest_expr <- Filter(
    \(x) identical(x$workflow, "tempest-evidence"),
    cmp$expression
  )
  hc_def <- find_item(
    tempest_expr,
    "definition_changed",
    "claim$high_confidence"
  )
  expect_identical(hc_def$from$expression, "confidence >= 0.8")
  expect_identical(hc_def$to$expression, "confidence >= 0.9")
  expect_length(
    Filter(
      \(x) identical(x$target, "claim$mean_confidence"),
      tempest_expr
    ),
    0L
  )
  find_item(tempest_expr, "table_constraint_expression_changed", "claim")

  # Metadata changes stay isolated from structure and expressions.
  tempest_meta <- Filter(
    \(x) identical(x$workflow, "tempest-evidence"),
    cmp$metadata
  )
  expect_contains(
    vapply(tempest_meta, \(x) x$kind, character(1)),
    c("dataset_metadata_changed", "glossary_term_changed")
  )

  # Binding retarget and unsupported markers are explicit.
  retarget <- find_item(
    cmp$bindings,
    "binding_retargeted",
    "tempest:evidence:excerpt"
  )
  expect_identical(retarget$from$field, "excerpt")
  expect_identical(retarget$to$field, "evidence_excerpt")

  tempest_unsupported <- vapply(
    Filter(\(x) identical(x$workflow, "tempest-evidence"), cmp$unsupported),
    \(x) x$code,
    character(1)
  )
  expect_contains(
    tempest_unsupported,
    c(
      "rename_not_inferred",
      "implicit_coercion_unsupported",
      "expression_semantics_not_parsed",
      "lossy_definition_kind_grain",
      "binding_retarget_not_data_equivalence"
    )
  )
})

test_that("Rill interpretation and preference evolution separates additive, type, display, reference, definition, and binding changes", {
  helpers <- evolution_load_helpers()
  scenario <- helpers$evolution_seed_application_store(
    withr::local_tempdir(),
    evolution_fixture_dir(),
    mode = "recorded"
  )
  cmp <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    scenario$v2,
    from_cli_revision = scenario$v1_cli_revision,
    to_cli_revision = scenario$v2_cli_revision
  )

  rill_struct <- Filter(
    \(x) identical(x$workflow, "rill-reader"),
    cmp$structural
  )
  find_item <- function(items, kind, target) {
    hits <- Filter(
      \(x) identical(x$kind, kind) && identical(x$target, target),
      items
    )
    expect_length(hits, 1L)
    hits[[1L]]
  }

  expect_identical(
    find_item(
      rill_struct,
      "column_added",
      "reader_preference.updated_note"
    )$compatibility,
    "additive"
  )
  expect_identical(
    find_item(rill_struct, "table_added", "document_snapshot")$compatibility,
    "additive"
  )

  conf_type <- find_item(
    rill_struct,
    "column_type_changed",
    "interpretation.confidence_score"
  )
  expect_identical(conf_type$from, "number")
  expect_identical(conf_type$to, "enum")

  summary_display <- find_item(
    rill_struct,
    "column_display_changed",
    "interpretation.summary"
  )
  expect_identical(summary_display$compatibility, "policy_sensitive")
  expect_identical(summary_display$direction, "tightened")
  expect_identical(summary_display$grants_access, FALSE)

  anchor_ref <- find_item(
    rill_struct,
    "column_reference_changed",
    "interpretation.anchor_id"
  )
  expect_identical(
    anchor_ref$from,
    list(table = "document_anchor", column = "id")
  )
  expect_identical(
    anchor_ref$to,
    list(table = "document_snapshot", column = "id")
  )

  rill_expr <- Filter(\(x) identical(x$workflow, "rill-reader"), cmp$expression)
  tentative <- find_item(
    rill_expr,
    "definition_changed",
    "interpretation$tentative"
  )
  expect_identical(tentative$from$expression, "stance = 'hypothesis'")
  expect_identical(
    tentative$to$expression,
    "stance = 'hypothesis' OR stance = 'critique'"
  )

  # Qualified bindings isolate the condition qualifier update without noise on
  # unchanged bindings.
  rill_bindings <- Filter(
    \(x) identical(x$workflow, "rill-reader"),
    cmp$bindings
  )
  expect_setequal(
    vapply(rill_bindings, \(x) x$target, character(1)),
    c(
      "rill:interpretation:id",
      "rill:interpretation:anchor",
      "rill:interpretation-anchors-document"
    )
  )
  expect_all_equal(
    vapply(rill_bindings, \(x) x$kind, character(1)),
    "binding_qualifier_changed"
  )
  expect_identical(rill_bindings[[1L]]$from$condition, "live-anchor")
  expect_identical(rill_bindings[[1L]]$to$condition, "pinned-snapshot")

  # Shared vocabulary term prose edits stay under metadata; assertion addition
  # stays under bindings; retracted/negated assertion stays untouched.
  shared_meta <- Filter(
    \(x) identical(x$workflow, "shared-vocabulary"),
    cmp$metadata
  )
  expect_contains(
    vapply(shared_meta, \(x) x$target, character(1)),
    "urn:example:evolution:interpretation"
  )
  find_item(cmp$bindings, "assertion_added", "assertion:tempest:2")
  retracted <- Filter(
    \(a) identical(a$id, "assertion:rill:1"),
    scenario$v2@bindings$assertions
  )[[1L]]
  expect_identical(retracted$status, "retracted")
  expect_identical(retracted$negated, TRUE)
})

test_that("CLI rebuilds and export-format changes stay separate from changes in meaning", {
  helpers <- evolution_load_helpers()
  v1_dir <- evolution_copy_release_dir("v1")
  store <- graft_store(withr::local_tempdir(), create = TRUE)

  old_pub <- helpers$evolution_publish_release(
    store,
    v1_dir,
    mode = "recorded",
    package_version = "0.1.0",
    binary_sha256 = strrep("1", 64L),
    cli_revision = "0161d460b6eb70d337028f8eddbf2f443bcb8f67"
  )
  v1_root <- old_pub$release@selection@roots[[1L]]
  artifact_ref <- graft_save(
    store,
    "Pinned note",
    id = "note:pinned",
    dependencies = v1_root
  )
  graft_accept(
    store,
    artifact_ref,
    stream = "pilot:pinned",
    expected = NULL,
    key = "accept-1",
    actor = "reviewer",
    reason = "Initial review",
    purpose = "research"
  )

  # Case A: CLI upgrade with identical source YAML and identical export model.
  rebuilt_pub <- helpers$evolution_publish_release(
    store,
    v1_dir,
    mode = "recorded",
    package_version = "0.2.0",
    binary_sha256 = strrep("2", 64L),
    cli_revision = "deadbeef00000000000000000000000000000001"
  )
  cmp_rebuild <- helpers$evolution_compare_releases(
    store,
    old_pub$release,
    rebuilt_pub$release,
    from_cli_revision = old_pub$cli_revision,
    to_cli_revision = rebuilt_pub$cli_revision
  )
  expect_length(cmp_rebuild$build_provenance, 2L)
  expect_all_equal(
    vapply(cmp_rebuild$build_provenance, \(x) x$kind, character(1)),
    "producer_rebuild_unchanged_source"
  )
  expect_all_equal(
    vapply(cmp_rebuild$build_provenance, \(x) x$source_changed, logical(1)),
    FALSE
  )
  expect_length(cmp_rebuild$export_format, 0L)
  expect_length(cmp_rebuild$structural, 0L)
  expect_length(cmp_rebuild$metadata, 0L)
  expect_length(cmp_rebuild$expression, 0L)
  expect_length(cmp_rebuild$bindings, 0L)
  expect_length(cmp_rebuild$unsupported, 0L)
  expect_identical(cmp_rebuild$summary$provenance_changed, TRUE)
  expect_identical(cmp_rebuild$summary$meaning_changed, FALSE)
  expect_identical(cmp_rebuild$summary$review_required, FALSE)

  affected_rebuild <- helpers$evolution_affected_selections(store, cmp_rebuild)
  expect_length(affected_rebuild, 1L)
  expect_identical(affected_rebuild[[1L]]$review_disposition, "provenance_only")
  expect_identical(affected_rebuild[[1L]]$meaning_affected, FALSE)

  # Case B: Export format `$version` changes on unchanged YAML (0.1.0 -> 0.2.0).
  recorded <- jsonlite::read_json(
    file.path(v1_dir, "recorded-exports.json"),
    simplifyVector = FALSE
  )
  bumped_tempest <- recorded$dictionaries[[
    "urn:example:evolution:dictionary:tempest-evidence:v1"
  ]]
  bumped_tempest[["$version"]] <- "0.2.0"
  unversioned_rill <- recorded$dictionaries[[
    "urn:example:evolution:dictionary:rill-reader:v1"
  ]]
  unversioned_rill[["$version"]] <- NULL

  format_pub <- helpers$evolution_publish_release(
    store,
    v1_dir,
    mode = "recorded",
    export_overrides = list(
      "tempest-evidence" = bumped_tempest,
      "rill-reader" = unversioned_rill
    ),
    package_version = "0.2.0",
    binary_sha256 = strrep("3", 64L),
    cli_revision = "deadbeef00000000000000000000000000000002"
  )
  cmp_format <- helpers$evolution_compare_releases(
    store,
    old_pub$release,
    format_pub$release,
    from_cli_revision = old_pub$cli_revision,
    to_cli_revision = format_pub$cli_revision
  )
  expect_identical(cmp_format$summary$format_changed, TRUE)
  expect_identical(cmp_format$summary$meaning_changed, FALSE)
  expect_length(cmp_format$structural, 0L)
  expect_contains(
    vapply(cmp_format$export_format, \(x) x$kind, character(1)),
    c(
      "export_format_version_changed",
      "format_unsupported_version",
      "format_missing_version"
    )
  )
  expect_contains(
    vapply(cmp_format$unsupported, \(x) x$code, character(1)),
    "export_format_changed"
  )
  affected_format <- helpers$evolution_affected_selections(store, cmp_format)
  expect_identical(
    affected_format[[1L]]$review_disposition,
    "format_review_required"
  )

  # Case C: Same `$version` (0.1.0), but newer CLI adds an unknown export key.
  extra_key_tempest <- recorded$dictionaries[[
    "urn:example:evolution:dictionary:tempest-evidence:v1"
  ]]
  extra_key_tempest$tables[[1L]]$columns[[1L]]$preview_hint <- "experimental"
  extra_pub <- helpers$evolution_publish_release(
    store,
    v1_dir,
    mode = "recorded",
    export_overrides = list("tempest-evidence" = extra_key_tempest),
    binary_sha256 = strrep("4", 64L)
  )
  cmp_extra <- helpers$evolution_compare_releases(
    store,
    old_pub$release,
    extra_pub$release
  )
  expect_contains(
    vapply(cmp_extra$export_format, \(x) x$kind, character(1)),
    c("format_unknown_keys", "export_output_changed_for_identical_source")
  )
  expect_contains(
    vapply(cmp_extra$unsupported, \(x) x$code, character(1)),
    "export_format_unknown_keys"
  )
  expect_length(cmp_extra$structural, 0L)

  # Case D: export-data profiling fields are flagged as export-format drift.
  profiled_tempest <- recorded$dictionaries[[
    "urn:example:evolution:dictionary:tempest-evidence:v1"
  ]]
  profiled_tempest$tables[[1L]]$rows <- 12L
  profiled_tempest$tables[[1L]]$columns[[1L]]$profile <- list(missing = 0L)
  profile_pub <- helpers$evolution_publish_release(
    store,
    v1_dir,
    mode = "recorded",
    export_overrides = list("tempest-evidence" = profiled_tempest),
    binary_sha256 = strrep("5", 64L)
  )
  cmp_profile <- helpers$evolution_compare_releases(
    store,
    old_pub$release,
    profile_pub$release
  )
  expect_contains(
    vapply(cmp_profile$export_format, \(x) x$kind, character(1)),
    "format_profile_data_present"
  )
  expect_contains(
    vapply(cmp_profile$unsupported, \(x) x$code, character(1)),
    "export_format_changed"
  )
  expect_length(cmp_profile$structural, 0L)

  # Case E: Same `$version` (0.1.0), but a translation drops/renames `target`.
  reshaped_trans <- recorded$dictionaries[[
    "urn:example:evolution:dictionary:tempest-evidence:v1"
  ]]
  reshaped_trans$tables[[2L]]$definitions[[1L]]$translations[[
    1L
  ]]$target <- NULL
  reshaped_trans$tables[[2L]]$definitions[[1L]]$translations[[
    1L
  ]]$dialect <- "SQL(duckdb)"
  reshaped_pub <- helpers$evolution_publish_release(
    store,
    v1_dir,
    mode = "recorded",
    export_overrides = list("tempest-evidence" = reshaped_trans),
    binary_sha256 = strrep("6", 64L)
  )
  cmp_reshaped <- helpers$evolution_compare_releases(
    store,
    old_pub$release,
    reshaped_pub$release
  )
  expect_contains(
    vapply(cmp_reshaped$export_format, \(x) x$kind, character(1)),
    c("format_shape_changed", "format_unknown_keys")
  )
  expect_contains(
    vapply(cmp_reshaped$unsupported, \(x) x$code, character(1)),
    "export_format_changed"
  )
  expect_length(cmp_reshaped$structural, 0L)
  expect_length(cmp_reshaped$expression, 0L)
})

test_that("reopening preserves v1 bytes without coercion and reviewed corrections keep earlier results intact", {
  helpers <- evolution_load_helpers()
  store_path <- withr::local_tempdir()
  scenario <- helpers$evolution_seed_application_store(
    store_path,
    evolution_fixture_dir(),
    mode = "recorded"
  )

  # Publishing v2 never records an implicit acceptance or modifies v1 history.
  expect_length(graft_history(scenario$store, "tempest:pilot"), 1L)
  expect_length(graft_history(scenario$store, "rill:interpretation:doc-1"), 1L)

  # Reopen offline with DATA_DICT disabled and verify v1 bytes and bindings.
  withr::local_envvar(DATA_DICT = "/missing/data-dict")
  reopened <- graft_store(store_path)
  reread_v1 <- graft_read_vocabulary(reopened, scenario$v1)
  expect_identical(reread_v1, scenario$v1)

  # Reopen in an independent R process as well.
  fresh_v1_id <- callr::r(
    function(checkout, path, sel_id) {
      if (!is.null(checkout)) {
        pkgload::load_all(checkout, quiet = TRUE)
      }
      Sys.setenv(DATA_DICT = "/missing/data-dict")
      store <- graft::graft_store(path)
      graft::graft_read_vocabulary(store, sel_id)@selection@id
    },
    args = list(
      checkout = graft_checkout(),
      path = store_path,
      sel_id = scenario$v1@selection@id
    )
  )
  expect_identical(fresh_v1_id, scenario$v1@selection@id)

  # Earlier Tempest and Rill artifacts retain exact v1 values with no coercion.
  v1_evidence <- jsonlite::fromJSON(
    rawToChar(graft_read(reopened, scenario$refs$tempest_evidence_v1)@bytes),
    simplifyVector = FALSE
  )
  expect_identical(
    v1_evidence$excerpt,
    "Recovery reached 82 percent in batch A."
  )
  expect_identical(v1_evidence$page_number, 12L)
  expect_identical(v1_evidence$source_id, "source:paper-1")

  v1_interp <- jsonlite::fromJSON(
    rawToChar(graft_read(reopened, scenario$refs$rill_interp_v1)@bytes),
    simplifyVector = FALSE
  )
  expect_identical(v1_interp$confidence_score, 0.75)

  # Record an explicit reviewed Tempest correction under v2.
  correction <- helpers$evolution_record_reviewed_correction(scenario)
  history <- graft_history(reopened, "tempest:pilot")
  expect_length(history, 2L)
  expect_identical(history[[1L]]@id, scenario$decisions$tempest_v1@id)
  expect_identical(history[[2L]]@id, correction$decision@id)
  expect_identical(history[[2L]]@previous, history[[1L]]@id)

  # Current consultation returns the reviewed v2 correction.
  current <- graft_recall(
    reopened,
    stream = "tempest:pilot",
    purpose = "research-evidence",
    eligible = TRUE
  )
  expect_identical(current@status, "accepted")
  expect_match(current@roots[[1L]]@data, "62%", fixed = TRUE)
  expect_contains(
    vapply(current@selection@artifacts, \(r) r@id, character(1)),
    "urn:example:evolution:bindings:v2"
  )

  # Historical v1 selection remains completely inspectable and un-reinterpreted.
  old_selection <- graft_read_selection(reopened, history[[1L]]@selection)
  expect_contains(
    vapply(old_selection@artifacts, \(r) r@id, character(1)),
    "urn:example:evolution:bindings:v1"
  )
  old_report <- graft_read(reopened, old_selection@roots[[1L]])
  expect_match(old_report@data, "82%", fixed = TRUE)
  old_claim <- jsonlite::fromJSON(
    rawToChar(graft_read(reopened, scenario$refs$tempest_claim_v1)@bytes),
    simplifyVector = FALSE
  )
  expect_identical(old_claim$confidence, 0.85)
})

test_that("affected selection reporting separates affected, workflow-scoped, withdrawn, and unaffected selections", {
  helpers <- evolution_load_helpers()
  scenario <- helpers$evolution_seed_application_store(
    withr::local_tempdir(),
    evolution_fixture_dir(),
    mode = "recorded"
  )
  cmp <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    scenario$v2,
    from_cli_revision = scenario$v1_cli_revision,
    to_cli_revision = scenario$v2_cli_revision
  )

  ad_hoc <- graft_select(scenario$store, scenario$refs$tempest_claim_v1)
  affected <- helpers$evolution_affected_selections(
    scenario$store,
    cmp,
    selections = list(tempest_claim = ad_hoc)
  )
  by_id <- stats::setNames(
    affected,
    vapply(affected, \(x) x$entry_id, character(1))
  )

  expect_identical(
    by_id[["stream:tempest:pilot"]]$review_disposition,
    "review_required"
  )
  expect_identical(
    by_id[["stream:rill:interpretation:doc-1"]]$review_disposition,
    "review_required"
  )
  expect_identical(
    by_id[["stream:rill:preference:tone"]]$review_disposition,
    "review_required"
  )
  expect_identical(
    by_id[["stream:rill:preference:tone"]]$matched_workflows,
    "rill-reader"
  )
  expect_identical(
    by_id[["stream:rill:interpretation:withdrawn"]]$review_disposition,
    "withdrawn_historical_only"
  )
  expect_identical(
    by_id[[
      "stream:rill:interpretation:withdrawn"
    ]]$current_consultation_eligible,
    FALSE
  )
  expect_identical(
    by_id[["stream:project:general-note"]]$review_disposition,
    "unaffected"
  )
  expect_identical(
    by_id[["stream:project:general-note"]]$affected,
    FALSE
  )
  expect_identical(
    by_id[["selection:tempest_claim"]]$review_disposition,
    "review_required"
  )

  # Workflow scoping: when only tempest-evidence changes, a selection bound only
  # to rill-reader remains unaffected.
  v1_dir <- evolution_copy_release_dir("v1")
  tempest_yaml_path <- file.path(v1_dir, "tempest-evidence.yaml")
  yaml_text <- readLines(tempest_yaml_path, warn = FALSE)
  yaml_text <- sub(
    'number: "1.0.0"',
    'number: "1.1.0"',
    yaml_text,
    fixed = TRUE
  )
  writeLines(yaml_text, tempest_yaml_path)
  b_v1 <- jsonlite::read_json(file.path(v1_dir, "bindings.json"))
  b_v1$release <- "urn:example:evolution:bindings:v1-1"
  b_v1$dictionaries[[1L]]$sha256 <- digest::digest(
    file = tempest_yaml_path,
    algo = "sha256"
  )
  jsonlite::write_json(
    b_v1,
    file.path(v1_dir, "bindings.json"),
    auto_unbox = TRUE,
    pretty = TRUE
  )
  recorded_v1 <- jsonlite::read_json(
    file.path(v1_dir, "recorded-exports.json"),
    simplifyVector = FALSE
  )
  tempest_only <- recorded_v1$dictionaries[[
    "urn:example:evolution:dictionary:tempest-evidence:v1"
  ]]
  tempest_only$version$number <- "1.1.0"
  pub_tempest_only <- helpers$evolution_publish_release(
    scenario$store,
    v1_dir,
    mode = "recorded",
    export_overrides = list("tempest-evidence" = tempest_only)
  )
  cmp_tempest_only <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    pub_tempest_only$release
  )
  expect_length(cmp_tempest_only$export_format, 0L)
  aff_tempest_only <- helpers$evolution_affected_selections(
    scenario$store,
    cmp_tempest_only
  )
  by_id_t <- stats::setNames(
    aff_tempest_only,
    vapply(aff_tempest_only, \(x) x$entry_id, character(1))
  )
  expect_identical(
    by_id_t[["stream:rill:preference:tone"]]$review_disposition,
    "unaffected"
  )
  expect_identical(
    by_id_t[["stream:tempest:pilot"]]$review_disposition,
    "review_required"
  )

  # Adding only a new workflow dictionary affects whole-release selections while
  # leaving direct single-dictionary selections unaffected.
  v1_added_dir <- evolution_copy_release_dir("v1")
  extra_yaml <- file.path(v1_added_dir, "audit-log.yaml")
  writeLines(
    c(
      '$version: "0.1.0"',
      "$learn_more: https://data-dict.tidyverse.org/",
      "name: audit-log",
      'version: {number: "1.0.0"}',
      "tables:",
      "  - name: audit_event",
      "    columns:",
      "      - name: id",
      "        type: string",
      "        constraints: [primary_key]",
      '        examples: ["evt:1", "evt:2"]'
    ),
    extra_yaml
  )
  b_added <- jsonlite::read_json(file.path(v1_added_dir, "bindings.json"))
  b_added$release <- "urn:example:evolution:bindings:v1-plus-audit"
  b_added$dictionaries <- c(
    b_added$dictionaries,
    list(list(
      id = "urn:example:evolution:dictionary:audit-log:v1",
      workflow = "audit-log",
      path = "audit-log.yaml",
      sha256 = digest::digest(file = extra_yaml, algo = "sha256")
    ))
  )
  jsonlite::write_json(
    b_added,
    file.path(v1_added_dir, "bindings.json"),
    auto_unbox = TRUE,
    pretty = TRUE
  )
  rec_added <- jsonlite::read_json(
    file.path(v1_added_dir, "recorded-exports.json"),
    simplifyVector = FALSE
  )
  rec_added$dictionaries[[
    "urn:example:evolution:dictionary:audit-log:v1"
  ]] <- list(
    `$version` = "0.1.0",
    name = "audit-log",
    version = list(number = "1.0.0"),
    tables = list(list(
      name = "audit_event",
      columns = list(list(
        name = "id",
        type = "string",
        constraints = list("primary_key", "unique", "required"),
        examples = list("evt:1", "evt:2")
      ))
    ))
  )
  jsonlite::write_json(
    rec_added,
    file.path(v1_added_dir, "recorded-exports.json"),
    auto_unbox = TRUE,
    pretty = TRUE
  )
  pub_added <- helpers$evolution_publish_release(
    scenario$store,
    v1_added_dir,
    mode = "recorded"
  )
  cmp_added <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    pub_added$release
  )
  aff_added <- helpers$evolution_affected_selections(scenario$store, cmp_added)
  by_id_added <- stats::setNames(
    aff_added,
    vapply(aff_added, \(x) x$entry_id, character(1))
  )
  expect_identical(
    by_id_added[["stream:tempest:pilot"]]$review_disposition,
    "review_required"
  )
  expect_contains(
    by_id_added[["stream:tempest:pilot"]]$matched_workflows,
    "audit-log"
  )
  expect_identical(
    by_id_added[["stream:rill:preference:tone"]]$review_disposition,
    "unaffected"
  )

  # An added workflow with an unsupported export `$version` triggers
  # `format_review_required` for whole-release selections.
  rec_added_bad <- rec_added
  rec_added_bad$dictionaries[[
    "urn:example:evolution:dictionary:audit-log:v1"
  ]][["$version"]] <- "0.2.0"
  jsonlite::write_json(
    rec_added_bad,
    file.path(v1_added_dir, "recorded-exports.json"),
    auto_unbox = TRUE,
    pretty = TRUE
  )
  pub_added_bad <- helpers$evolution_publish_release(
    scenario$store,
    v1_added_dir,
    mode = "recorded"
  )
  cmp_added_bad <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    pub_added_bad$release
  )
  expect_identical(cmp_added_bad$summary$format_changed, TRUE)
  expect_contains(
    vapply(cmp_added_bad$export_format, \(x) x$kind, character(1)),
    "format_unsupported_version"
  )
  expect_contains(
    vapply(cmp_added_bad$unsupported, \(x) x$code, character(1)),
    "export_format_changed"
  )
  aff_added_bad <- helpers$evolution_affected_selections(
    scenario$store,
    cmp_added_bad
  )
  by_id_added_bad <- stats::setNames(
    aff_added_bad,
    vapply(aff_added_bad, \(x) x$entry_id, character(1))
  )
  expect_identical(
    by_id_added_bad[["stream:tempest:pilot"]]$review_disposition,
    "format_review_required"
  )
  expect_identical(
    by_id_added_bad[["stream:rill:preference:tone"]]$review_disposition,
    "unaffected"
  )

  # Direct bindings/context dependencies match workflow binding changes, and a
  # binding moving between workflows flags consumers of the original workflow.
  v1_insp <- helpers$evolution_inspect_release(scenario$store, scenario$v1)
  bindings_only_ref <- graft_save(
    scenario$store,
    "Consumer pinned directly to bindings",
    id = "note:bindings-only",
    dependencies = v1_insp$bindings_ref
  )
  context_only_ref <- graft_save(
    scenario$store,
    "Consumer pinned directly to context",
    id = "note:context-only",
    dependencies = v1_insp$context_ref
  )
  bindings_only_sel <- graft_select(scenario$store, bindings_only_ref)
  context_only_sel <- graft_select(scenario$store, context_only_ref)

  v1_move_dir <- evolution_copy_release_dir("v1")
  b_move <- jsonlite::read_json(file.path(v1_move_dir, "bindings.json"))
  b_move$release <- "urn:example:evolution:bindings:v1-binding-move"
  idx <- which(
    vapply(b_move$bindings, \(x) x$id, character(1)) == "rill:preference:id"
  )
  b_move$bindings[[
    idx
  ]]$dictionary <- "urn:example:evolution:dictionary:tempest-evidence:v1"
  b_move$bindings[[idx]]$table <- "source"
  b_move$bindings[[idx]]$field <- "title"
  b_move$bindings[[idx]]$condition <- "moved-to-tempest"
  jsonlite::write_json(
    b_move,
    file.path(v1_move_dir, "bindings.json"),
    auto_unbox = TRUE,
    pretty = TRUE
  )
  pub_move <- helpers$evolution_publish_release(
    scenario$store,
    v1_move_dir,
    mode = "recorded"
  )
  cmp_move <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    pub_move$release
  )
  aff_move <- helpers$evolution_affected_selections(
    scenario$store,
    cmp_move,
    selections = list(
      bindings_only = bindings_only_sel,
      context_only = context_only_sel
    )
  )
  by_id_move <- stats::setNames(
    aff_move,
    vapply(aff_move, \(x) x$entry_id, character(1))
  )
  expect_identical(
    by_id_move[["selection:bindings_only"]]$review_disposition,
    "review_required"
  )
  expect_contains(
    by_id_move[["selection:bindings_only"]]$change_categories,
    "bindings"
  )
  expect_identical(
    by_id_move[["selection:context_only"]]$review_disposition,
    "review_required"
  )
  expect_identical(
    by_id_move[["stream:rill:preference:tone"]]$review_disposition,
    "review_required"
  )
  expect_contains(
    by_id_move[["stream:rill:preference:tone"]]$change_categories,
    "bindings"
  )
})

test_that("dictionary changes never grant access, bypass eligibility, or resurrect withdrawn or forgotten content", {
  helpers <- evolution_load_helpers()
  store_path <- withr::local_tempdir()
  scenario <- helpers$evolution_seed_application_store(
    store_path,
    evolution_fixture_dir(),
    mode = "recorded"
  )
  reopened <- graft_store(store_path)

  # v2 loosened `display: restricted` on Tempest `source.access_notes`, yet
  # host ineligibility still denies recall.
  expect_error(
    graft_recall(
      reopened,
      stream = "tempest:pilot",
      purpose = "research-evidence",
      eligible = FALSE
    ),
    class = "graft_ineligible_error"
  )

  # Publishing v2 never resurrects a withdrawn stream.
  withdrawn_recall <- graft_recall(
    reopened,
    stream = "rill:interpretation:withdrawn",
    purpose = "reader-context",
    eligible = TRUE
  )
  expect_identical(withdrawn_recall@status, "withdrawn")
  expect_length(withdrawn_recall@roots, 0L)
  expect_length(withdrawn_recall@artifacts, 0L)

  # Host-owned forgotten/denied policy excludes streams without inspecting their
  # selections or marking them eligible.
  cmp <- helpers$evolution_compare_releases(
    reopened,
    scenario$v1,
    scenario$v2
  )
  affected <- helpers$evolution_affected_selections(
    reopened,
    cmp,
    policy = list(
      forgotten_streams = "rill:interpretation:doc-1",
      denied_streams = "tempest:pilot"
    )
  )
  by_id <- stats::setNames(
    affected,
    vapply(affected, \(x) x$entry_id, character(1))
  )
  expect_identical(
    by_id[["stream:rill:interpretation:doc-1"]]$review_disposition,
    "host_forgotten_excluded"
  )
  expect_identical(
    by_id[["stream:rill:interpretation:doc-1"]]$current_consultation_eligible,
    FALSE
  )
  expect_length(by_id[["stream:rill:interpretation:doc-1"]]$root_refs, 0L)
  expect_identical(
    by_id[["stream:tempest:pilot"]]$review_disposition,
    "host_denied_excluded"
  )
  expect_identical(
    by_id[["stream:tempest:pilot"]]$current_consultation_eligible,
    FALSE
  )
})

test_that("normalized comparisons ignore JSON key order and unordered constraint order", {
  helpers <- evolution_load_helpers()
  v1_dir <- evolution_copy_release_dir("v1")
  store <- graft_store(withr::local_tempdir(), create = TRUE)
  pub_a <- helpers$evolution_publish_release(store, v1_dir, mode = "recorded")

  recorded <- jsonlite::read_json(
    file.path(v1_dir, "recorded-exports.json"),
    simplifyVector = FALSE
  )
  reordered <- recorded$dictionaries[[
    "urn:example:evolution:dictionary:tempest-evidence:v1"
  ]]
  reordered <- rev(reordered)
  reordered$tables[[1L]]$columns[[1L]]$constraints <- list(
    "required",
    "primary_key",
    "unique"
  )
  reordered$relationships <- rev(reordered$relationships)

  pub_b <- helpers$evolution_publish_release(
    store,
    v1_dir,
    mode = "recorded",
    export_overrides = list("tempest-evidence" = reordered)
  )
  cmp <- helpers$evolution_compare_releases(store, pub_a$release, pub_b$release)

  expect_length(cmp$structural, 0L)
  expect_length(cmp$metadata, 0L)
  expect_length(cmp$expression, 0L)
  expect_length(cmp$bindings, 0L)
  expect_identical(cmp$summary$meaning_changed, FALSE)
  expect_contains(
    vapply(cmp$export_format, \(x) x$kind, character(1)),
    "export_output_changed_for_identical_source"
  )

  # Reordering JSON keys inside qualified assertions produces zero binding diff.
  b_reordered <- jsonlite::read_json(file.path(v1_dir, "bindings.json"))
  b_reordered$assertions <- lapply(b_reordered$assertions, rev)
  jsonlite::write_json(
    b_reordered,
    file.path(v1_dir, "bindings.json"),
    auto_unbox = TRUE,
    pretty = TRUE
  )
  pub_c <- helpers$evolution_publish_release(store, v1_dir, mode = "recorded")
  cmp_c <- helpers$evolution_compare_releases(
    store,
    pub_a$release,
    pub_c$release
  )
  expect_length(cmp_c$bindings, 0L)
  expect_length(cmp_c$export_format, 0L)
  expect_identical(cmp_c$summary$meaning_changed, FALSE)
})

test_that("live pinned data-dict CLI validates, exports, and classifies v1 -> v2 evolution", {
  skip_if_not_installed("datadict")
  available <- nzchar(datadict::dd_path(check = FALSE))
  if (identical(Sys.getenv("GRAFT_REQUIRE_VOCABULARY"), "true") && !available) {
    stop("Vocabulary integration requires the pinned data-dict binary")
  }
  skip_if_not(available, "data-dict binary is unavailable")

  helpers <- evolution_load_helpers()
  fixture_copy <- withr::local_tempdir()
  for (version in c("v1", "v2")) {
    dir.create(file.path(fixture_copy, version))
    src <- file.path(evolution_fixture_dir(), version)
    file.copy(
      list.files(src, full.names = TRUE),
      file.path(fixture_copy, version)
    )
  }

  store_path <- withr::local_tempdir()
  scenario <- helpers$evolution_seed_application_store(
    store_path,
    fixture_copy,
    mode = "live"
  )
  expect_identical(scenario$mode, "live-cli")

  cmp <- helpers$evolution_compare_releases(
    scenario$store,
    scenario$v1,
    scenario$v2,
    from_cli_revision = helpers$EVOLUTION_PINNED_CLI_REVISION,
    to_cli_revision = helpers$EVOLUTION_PINNED_CLI_REVISION
  )
  expect_length(cmp$build_provenance, 0L)
  expect_length(cmp$export_format, 0L)
  expect_identical(cmp$summary$meaning_changed, TRUE)
  expect_contains(
    vapply(
      cmp$structural,
      \(x) paste(x$workflow, x$kind, x$target),
      character(1)
    ),
    c(
      "tempest-evidence column_added claim.review_notes",
      "tempest-evidence column_removed claim_evidence.excerpt",
      "tempest-evidence column_added claim_evidence.evidence_excerpt",
      "tempest-evidence column_type_changed claim_evidence.page_number",
      "tempest-evidence column_display_changed source.access_notes",
      "tempest-evidence column_reference_changed claim_evidence.source_id",
      "rill-reader column_added reader_preference.updated_note",
      "rill-reader column_type_changed interpretation.confidence_score",
      "rill-reader column_display_changed interpretation.summary",
      "rill-reader column_reference_changed interpretation.anchor_id"
    )
  )
  expect_contains(
    vapply(cmp$expression, \(x) paste(x$workflow, x$target), character(1)),
    c(
      "tempest-evidence claim$high_confidence",
      "rill-reader interpretation$tentative"
    )
  )
  expect_contains(
    vapply(cmp$unsupported, \(x) x$code, character(1)),
    c(
      "rename_not_inferred",
      "implicit_coercion_unsupported",
      "expression_semantics_not_parsed",
      "lossy_definition_kind_grain",
      "binding_retarget_not_data_equivalence"
    )
  )

  # Historical offline reopen succeeds after deleting source files and disabling CLI.
  unlink(fixture_copy, recursive = TRUE)
  withr::local_envvar(DATA_DICT = "/missing/data-dict")
  reopened <- graft_store(store_path)
  expect_identical(graft_read_vocabulary(reopened, scenario$v1), scenario$v1)
})
