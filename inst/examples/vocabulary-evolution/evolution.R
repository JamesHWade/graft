# Reviewable data-dict evolution fixture for an existing Graft store.
#
# Proposed host-side comparison and impact-reporting helpers built solely on
# Graft's public API. They do not add package exports, parse dictionary YAML,
# parse expression strings, coerce stored records, or grant access/acceptance.

EVOLUTION_PINNED_CLI_REVISION <- "0161d460b6eb70d337028f8eddbf2f443bcb8f67"
EVOLUTION_EXPORT_FORMAT_VERSION <- "0.1.0"

EVOLUTION_EXPORT_KEYS <- list(
  top = c(
    "$version",
    "name",
    "label",
    "description",
    "details",
    "todo",
    "origin",
    "learn_more",
    "version",
    "tables",
    "relationships",
    "glossary"
  ),
  table = c(
    "name",
    "label",
    "description",
    "details",
    "todo",
    "origin",
    "source",
    "rows",
    "columns",
    "constraints",
    "definitions"
  ),
  column = c(
    "name",
    "label",
    "description",
    "details",
    "todo",
    "display",
    "type",
    "units",
    "time_zone",
    "constraints",
    "references",
    "referenced_by",
    "values",
    "value_labels",
    "range",
    "examples",
    "fields",
    "assertions",
    "profile"
  ),
  assertion = c(
    "expression",
    "language",
    "canonical",
    "fidelity",
    "notes",
    "description",
    "columns",
    "definitions",
    "translations"
  ),
  definition = c(
    "name",
    "label",
    "description",
    "details",
    "todo",
    "expression",
    "language",
    "canonical",
    "fidelity",
    "notes",
    "kind",
    "type",
    "columns",
    "definitions",
    "translations"
  ),
  translation = c("target", "code", "error", "notes"),
  relationship = c(
    "description",
    "todo",
    "cardinality",
    "declared_cardinality",
    "pairs",
    "join",
    "aliases",
    "conflicts"
  ),
  glossary = c("term", "definition")
)

evolution_or <- function(x, y) {
  if (is.null(x)) y else x
}

evolution_sorted_names <- function(x) {
  if (is.null(x) || !length(x)) {
    return(character())
  }
  sort(as.character(x), method = "radix")
}

evolution_json_string <- function(x) {
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null"))
}

evolution_abort <- function(message, subclass = "graft_evolution_error") {
  rlang::abort(
    message = message,
    class = unique(c(subclass, "graft_evolution_error")),
    call = rlang::caller_env()
  )
}

evolution_is_object <- function(x) {
  is.list(x) &&
    !is.object(x) &&
    !is.null(names(x)) &&
    !anyDuplicated(names(x))
}

evolution_is_array <- function(x) {
  is.list(x) && !is.object(x) && is.null(names(x))
}

evolution_is_scalar_text <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) && nzchar(x)
}

evolution_canonical_value <- function(x) {
  if (!is.list(x) || is.object(x)) {
    return(x)
  }
  out <- lapply(x, evolution_canonical_value)
  nms <- names(x)
  if (is.null(nms)) {
    return(out)
  }
  names(out) <- nms
  out[order(nms, method = "radix")]
}

evolution_encode_json <- function(x) {
  charToRaw(enc2utf8(as.character(jsonlite::toJSON(
    x,
    auto_unbox = TRUE,
    null = "null",
    digits = NA
  ))))
}

evolution_canonical_json <- function(x) {
  as.character(jsonlite::toJSON(
    evolution_canonical_value(x),
    auto_unbox = TRUE,
    null = "null",
    digits = NA
  ))
}

evolution_sha256_bytes <- function(bytes) {
  digest::digest(bytes, algo = "sha256", serialize = FALSE)
}

evolution_sha256_value <- function(x) {
  evolution_sha256_bytes(charToRaw(enc2utf8(evolution_canonical_json(x))))
}

evolution_ref_key <- function(ref) {
  paste0(S7::prop(ref, "id"), "@", S7::prop(ref, "revision"))
}

evolution_read_bytes <- function(path) {
  if (
    !evolution_is_scalar_text(path) || !file.exists(path) || dir.exists(path)
  ) {
    evolution_abort(paste0("Missing regular file: ", path))
  }
  size <- file.info(path)$size
  readBin(path, what = "raw", n = size)
}

evolution_parse_json_bytes <- function(bytes, label = "JSON") {
  tryCatch(
    jsonlite::fromJSON(rawToChar(bytes), simplifyVector = FALSE),
    error = function(e) {
      evolution_abort(paste0("Invalid ", label, ": ", conditionMessage(e)))
    }
  )
}

evolution_has_live_cli <- function() {
  requireNamespace("datadict", quietly = TRUE) &&
    nzchar(datadict::dd_path(check = FALSE))
}

evolution_context_value <- function(x) {
  text <- as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null"))
  runs <- gregexpr("`+", text)[[1L]]
  width <- max(0L, attr(runs, "match.length")) + 1L
  delimiter <- strrep("`", width)
  paste0(delimiter, " ", text, " ", delimiter)
}

evolution_render_context <- function(b, v, bindings_digest) {
  records <- function(x) {
    c(
      "```json",
      as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null")),
      "```"
    )
  }
  value <- evolution_context_value
  binding_prose <- function(x) {
    location <- if (identical(x$kind, "concept")) {
      x$field
    } else {
      paste(x$from, "->", x$to)
    }
    paste0(
      "Binding ",
      value(x$id),
      ": ",
      value(x$dictionary),
      " table ",
      value(x$table),
      " (",
      value(location),
      ") maps to ",
      x$kind,
      " ",
      value(x$term),
      ". Scope: ",
      value(x$scope),
      "; grain: ",
      value(x$grain),
      "; condition: ",
      value(x$condition),
      "."
    )
  }
  assertion_prose <- function(x) {
    paste0(
      "Assertion ",
      value(x$id),
      ": ",
      value(x$subject),
      " -> ",
      value(x$predicate),
      " -> ",
      value(x$object),
      ". Status: ",
      value(x$status),
      "; negated: ",
      tolower(as.character(x$negated)),
      "; source: ",
      value(x$source),
      "; time: ",
      value(x$time),
      "; scope: ",
      value(x$scope),
      "."
    )
  }
  c(
    "# Shared vocabulary",
    paste("Vocabulary release:", value(v$release)),
    paste("Binding release:", value(b$release)),
    paste("Vocabulary SHA-256:", b$vocabulary$sha256),
    paste("Bindings SHA-256:", bindings_digest),
    "Mappings support discovery. They do not authorize joins, comparison, access, or execution.",
    "Assertions retain direction and qualifiers. Retracted or negated assertions are not positive facts.",
    "## Terms",
    records(v$terms),
    "## Exact dictionary references",
    records(b$dictionaries),
    "## Binding explanations",
    vapply(b$bindings, binding_prose, character(1)),
    "## Assertion explanations",
    vapply(b$assertions, assertion_prose, character(1)),
    "## Exact binding records",
    records(b$bindings),
    "## Exact qualified assertion records",
    records(b$assertions)
  )
}

# Publish a vocabulary release into `store` using either the live data-dict CLI
# (`graft::graft_publish_vocabulary()`) or an explicitly labeled offline
# recorded-export fixture built solely with public `graft::graft_save()`,
# `graft::graft_select()`, and `graft::graft_read_vocabulary()`.
evolution_publish_release <- function(
  store,
  release_dir,
  mode = c("auto", "live", "recorded"),
  export_overrides = NULL,
  package_version = NULL,
  binary_sha256 = NULL,
  cli_revision = NULL
) {
  mode <- match.arg(mode)
  has_overrides <- !is.null(export_overrides) ||
    !is.null(package_version) ||
    !is.null(binary_sha256)
  if (identical(mode, "auto")) {
    mode <- if (evolution_has_live_cli() && !has_overrides) {
      "live"
    } else {
      "recorded"
    }
  }
  bindings_path <- file.path(release_dir, "bindings.json")
  if (identical(mode, "live")) {
    if (has_overrides) {
      evolution_abort(
        "Live CLI mode does not accept recorded export overrides."
      )
    }
    release <- graft::graft_publish_vocabulary(store, bindings_path)
    return(list(
      release = release,
      mode = "live-cli",
      cli_revision = cli_revision
    ))
  }
  evolution_publish_recorded_release(
    store = store,
    release_dir = release_dir,
    export_overrides = export_overrides,
    package_version = package_version,
    binary_sha256 = binary_sha256,
    cli_revision = cli_revision
  )
}

evolution_publish_recorded_release <- function(
  store,
  release_dir,
  export_overrides = NULL,
  package_version = NULL,
  binary_sha256 = NULL,
  cli_revision = NULL
) {
  bindings_bytes <- evolution_read_bytes(file.path(
    release_dir,
    "bindings.json"
  ))
  b <- evolution_parse_json_bytes(bindings_bytes, "bindings.json")
  vocab_bytes <- evolution_read_bytes(file.path(release_dir, b$vocabulary$path))
  if (!identical(evolution_sha256_bytes(vocab_bytes), b$vocabulary$sha256)) {
    evolution_abort("Pinned vocabulary file digest mismatch.")
  }
  v <- evolution_parse_json_bytes(vocab_bytes, "vocabulary.json")
  recorded <- evolution_parse_json_bytes(
    evolution_read_bytes(file.path(release_dir, "recorded-exports.json")),
    "recorded-exports.json"
  )
  pkg_ver <- if (is.null(package_version)) {
    recorded$package_version
  } else {
    package_version
  }
  bin_sha <- if (is.null(binary_sha256)) {
    recorded$binary_sha256
  } else {
    binary_sha256
  }
  rev_pin <- if (is.null(cli_revision)) {
    recorded$cli_revision
  } else {
    cli_revision
  }

  save_named <- function(name, bytes, media_type) {
    graft::graft_save(
      store,
      bytes,
      id = paste0(b$release, ":", name),
      media_type = media_type
    )
  }
  ref_record <- function(ref) {
    list(id = S7::prop(ref, "id"), revision = S7::prop(ref, "revision"))
  }

  bindings_ref <- save_named("bindings", bindings_bytes, "application/json")
  vocab_ref <- save_named("vocabulary", vocab_bytes, "application/json")
  dict_refs <- vector("list", length(b$dictionaries))
  dict_dep_refs <- list()

  for (i in seq_along(b$dictionaries)) {
    d <- b$dictionaries[[i]]
    yaml_bytes <- evolution_read_bytes(file.path(release_dir, d$path))
    if (!identical(evolution_sha256_bytes(yaml_bytes), d$sha256)) {
      evolution_abort(paste0("Pinned dictionary digest mismatch: ", d$path))
    }
    model <- recorded$dictionaries[[d$id]]
    if (
      !is.null(export_overrides) && !is.null(export_overrides[[d$workflow]])
    ) {
      model <- export_overrides[[d$workflow]]
    }
    if (is.null(model)) {
      evolution_abort(paste0("Missing recorded export for dictionary: ", d$id))
    }
    export_payload <- list(
      model = model,
      evidence = list(command = "validate-spec", status = 0L),
      package_version = pkg_ver,
      binary_sha256 = bin_sha
    )
    source_ref <- save_named(
      paste0("dictionary:", i),
      yaml_bytes,
      "application/yaml"
    )
    export_ref <- save_named(
      paste0("export:", i),
      evolution_encode_json(export_payload),
      "application/json"
    )
    dict_refs[[i]] <- list(
      id = d$id,
      source = ref_record(source_ref),
      export = ref_record(export_ref)
    )
    dict_dep_refs <- c(dict_dep_refs, list(source_ref, export_ref))
  }

  context_lines <- evolution_render_context(
    b,
    v,
    evolution_sha256_bytes(bindings_bytes)
  )
  context_ref <- save_named(
    "context",
    charToRaw(enc2utf8(paste(context_lines, collapse = "\n"))),
    "text/markdown"
  )
  dep_refs <- c(list(bindings_ref, vocab_ref, context_ref), dict_dep_refs)

  root_payload <- list(
    format = "graft-vocabulary-release/1",
    references = list(
      bindings = ref_record(bindings_ref),
      vocabulary = ref_record(vocab_ref),
      dictionaries = dict_refs,
      context = ref_record(context_ref)
    )
  )
  root_ref <- graft::graft_save(
    store,
    evolution_encode_json(root_payload),
    id = b$release,
    media_type = "application/json",
    dependencies = dep_refs
  )
  selection <- graft::graft_select(store, root_ref)
  release <- graft::graft_read_vocabulary(store, selection)
  list(
    release = release,
    mode = "recorded-fixture",
    cli_revision = rev_pin
  )
}

# Export-format verification (separate from dictionary meaning) ----------------

evolution_check_keys <- function(x, allowed, location) {
  if (!evolution_is_object(x)) {
    return(list(list(
      code = "format_shape_changed",
      location = location,
      detail = "Expected a JSON object with unique field names."
    )))
  }
  unknown <- setdiff(names(x), allowed)
  if (!length(unknown)) {
    return(list())
  }
  list(list(
    code = "format_unknown_keys",
    location = location,
    keys = sort(unknown, method = "radix"),
    detail = paste0(
      "Unrecognized export-spec key(s) at ",
      location,
      ": ",
      paste(sort(unknown, method = "radix"), collapse = ", ")
    )
  ))
}

evolution_is_string_array <- function(x) {
  evolution_is_array(x) &&
    all(vapply(x, evolution_is_scalar_text, logical(1)))
}

evolution_is_column_ref <- function(x) {
  evolution_is_object(x) &&
    setequal(names(x), c("table", "column")) &&
    evolution_is_scalar_text(x$table) &&
    evolution_is_scalar_text(x$column)
}

evolution_check_translation_format <- function(item, location) {
  issues <- evolution_check_keys(
    item,
    EVOLUTION_EXPORT_KEYS$translation,
    location
  )
  if (!evolution_is_object(item)) {
    return(issues)
  }
  if (!evolution_is_scalar_text(item$target)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_shape_changed",
      location = paste0(location, "$target"),
      detail = "Translation `target` must be a nonempty string."
    )
  }
  if (!is.null(item$notes) && !evolution_is_string_array(item$notes)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_shape_changed",
      location = paste0(location, "$notes"),
      detail = "Translation `notes` must be an array of strings."
    )
  }
  issues
}

evolution_check_assertion_format <- function(item, location) {
  issues <- evolution_check_keys(
    item,
    EVOLUTION_EXPORT_KEYS$assertion,
    location
  )
  if (!evolution_is_object(item)) {
    return(issues)
  }
  if (!evolution_is_scalar_text(item$expression)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_shape_changed",
      location = location,
      detail = "Assertion `expression` must be a nonempty string."
    )
  }
  for (field in c("notes", "columns", "definitions")) {
    if (!is.null(item[[field]]) && !evolution_is_string_array(item[[field]])) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(location, "$", field),
        detail = paste0("Assertion `", field, "` must be an array of strings.")
      )
    }
  }
  if (!is.null(item$translations)) {
    if (!evolution_is_array(item$translations)) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(location, "$translations"),
        detail = "Assertion `translations` must be an array."
      )
    } else {
      for (k in seq_along(item$translations)) {
        issues <- c(
          issues,
          evolution_check_translation_format(
            item$translations[[k]],
            paste0(location, "$translations[", k, "]")
          )
        )
      }
    }
  }
  issues
}

evolution_check_column_format <- function(col, location) {
  issues <- evolution_check_keys(col, EVOLUTION_EXPORT_KEYS$column, location)
  if (!evolution_is_object(col)) {
    return(issues)
  }
  if (!evolution_is_scalar_text(col$name)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_shape_changed",
      location = paste0(location, "$name"),
      detail = "Column `name` must be a nonempty string."
    )
  }
  if (!is.null(col$profile)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_profile_data_present",
      location = paste0(location, "$profile"),
      detail = "Column contains export-data profile output rather than pure export-spec."
    )
  }
  if (
    !is.null(col$constraints) && !evolution_is_string_array(col$constraints)
  ) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_shape_changed",
      location = paste0(location, "$constraints"),
      detail = "Column `constraints` must be an array of constraint strings."
    )
  }
  if (!is.null(col$references) && !evolution_is_column_ref(col$references)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_shape_changed",
      location = paste0(location, "$references"),
      detail = "Column `references` must be a {table, column} object."
    )
  }
  if (!is.null(col$referenced_by)) {
    valid_refs <- evolution_is_array(col$referenced_by) &&
      all(vapply(col$referenced_by, evolution_is_column_ref, logical(1)))
    if (!valid_refs) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(location, "$referenced_by"),
        detail = "Column `referenced_by` must be an array of {table, column} objects."
      )
    }
  }
  if (!is.null(col$values)) {
    valid_values <- evolution_is_array(col$values) &&
      all(vapply(
        col$values,
        \(v) is.atomic(v) && length(v) == 1L && !is.na(v),
        logical(1)
      ))
    if (!valid_values) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(location, "$values"),
        detail = "Column `values` must be an array of scalar values."
      )
    }
  }
  if (!is.null(col$assertions)) {
    if (!evolution_is_array(col$assertions)) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(location, "$assertions"),
        detail = "Column `assertions` must be an array."
      )
    } else {
      for (k in seq_along(col$assertions)) {
        issues <- c(
          issues,
          evolution_check_assertion_format(
            col$assertions[[k]],
            paste0(location, "$assertions[", k, "]")
          )
        )
      }
    }
  }
  if (!is.null(col$fields)) {
    if (!evolution_is_array(col$fields)) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(location, "$fields"),
        detail = "Struct `fields` must be an array."
      )
    } else {
      for (k in seq_along(col$fields)) {
        issues <- c(
          issues,
          evolution_check_column_format(
            col$fields[[k]],
            paste0(location, "$fields[", k, "]")
          )
        )
      }
    }
  }
  issues
}

evolution_check_export_format <- function(model, workflow) {
  issues <- evolution_check_keys(model, EVOLUTION_EXPORT_KEYS$top, workflow)
  version <- if (is.list(model)) model[["$version"]] else NULL
  if (is.null(version)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_missing_version",
      location = workflow,
      detail = "Retained export JSON has no `$version` field."
    )
  } else if (!evolution_is_scalar_text(version)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_invalid_version",
      location = workflow,
      detail = "Retained export `$version` is not a nonempty string."
    )
  } else if (!identical(version, EVOLUTION_EXPORT_FORMAT_VERSION)) {
    issues[[length(issues) + 1L]] <- list(
      code = "format_unsupported_version",
      location = workflow,
      version = version,
      detail = paste0(
        "Unsupported export-spec `$version` `",
        version,
        "`; baseline is `",
        EVOLUTION_EXPORT_FORMAT_VERSION,
        "`."
      )
    )
  }

  if (evolution_is_object(model) && evolution_is_array(model$tables)) {
    for (i in seq_along(model$tables)) {
      tbl <- model$tables[[i]]
      tloc <- paste0(
        workflow,
        "$tables[",
        if (is.list(tbl) && evolution_is_scalar_text(tbl$name)) tbl$name else i,
        "]"
      )
      issues <- c(
        issues,
        evolution_check_keys(tbl, EVOLUTION_EXPORT_KEYS$table, tloc)
      )
      if (!evolution_is_object(tbl)) {
        next
      }
      if (!is.null(tbl$rows)) {
        issues[[length(issues) + 1L]] <- list(
          code = "format_profile_data_present",
          location = paste0(tloc, "$rows"),
          detail = "Table contains export-data `rows` count rather than pure export-spec."
        )
      }
      if (evolution_is_array(tbl$columns)) {
        for (j in seq_along(tbl$columns)) {
          col <- tbl$columns[[j]]
          cloc <- paste0(
            tloc,
            "$columns[",
            if (is.list(col) && evolution_is_scalar_text(col$name)) {
              col$name
            } else {
              j
            },
            "]"
          )
          issues <- c(issues, evolution_check_column_format(col, cloc))
        }
      }
      if (!is.null(tbl$constraints)) {
        if (!evolution_is_array(tbl$constraints)) {
          issues[[length(issues) + 1L]] <- list(
            code = "format_shape_changed",
            location = paste0(tloc, "$constraints"),
            detail = "Table `constraints` must be an array."
          )
        } else {
          for (k in seq_along(tbl$constraints)) {
            issues <- c(
              issues,
              evolution_check_assertion_format(
                tbl$constraints[[k]],
                paste0(tloc, "$constraints[", k, "]")
              )
            )
          }
        }
      }
      if (!is.null(tbl$definitions)) {
        if (!evolution_is_array(tbl$definitions)) {
          issues[[length(issues) + 1L]] <- list(
            code = "format_shape_changed",
            location = paste0(tloc, "$definitions"),
            detail = "Table `definitions` must be an array."
          )
        } else {
          for (k in seq_along(tbl$definitions)) {
            def <- tbl$definitions[[k]]
            dloc <- paste0(
              tloc,
              "$definitions[",
              if (is.list(def) && evolution_is_scalar_text(def$name)) {
                def$name
              } else {
                k
              },
              "]"
            )
            issues <- c(
              issues,
              evolution_check_keys(def, EVOLUTION_EXPORT_KEYS$definition, dloc)
            )
            if (evolution_is_object(def)) {
              if (!evolution_is_scalar_text(def$name)) {
                issues[[length(issues) + 1L]] <- list(
                  code = "format_shape_changed",
                  location = paste0(dloc, "$name"),
                  detail = "Definition `name` must be a nonempty string."
                )
              }
              if (!evolution_is_scalar_text(def$expression)) {
                issues[[length(issues) + 1L]] <- list(
                  code = "format_shape_changed",
                  location = paste0(dloc, "$expression"),
                  detail = "Definition `expression` must be a nonempty string."
                )
              }
              for (field in c("notes", "columns", "definitions")) {
                if (
                  !is.null(def[[field]]) &&
                    !evolution_is_string_array(def[[field]])
                ) {
                  issues[[length(issues) + 1L]] <- list(
                    code = "format_shape_changed",
                    location = paste0(dloc, "$", field),
                    detail = paste0(
                      "Definition `",
                      field,
                      "` must be an array of strings."
                    )
                  )
                }
              }
            }
            if (evolution_is_object(def) && !is.null(def$translations)) {
              if (!evolution_is_array(def$translations)) {
                issues[[length(issues) + 1L]] <- list(
                  code = "format_shape_changed",
                  location = paste0(dloc, "$translations"),
                  detail = "Definition `translations` must be an array."
                )
              } else {
                for (m in seq_along(def$translations)) {
                  issues <- c(
                    issues,
                    evolution_check_translation_format(
                      def$translations[[m]],
                      paste0(dloc, "$translations[", m, "]")
                    )
                  )
                }
              }
            }
          }
        }
      }
    }
  }

  if (evolution_is_object(model) && !is.null(model$relationships)) {
    if (!evolution_is_array(model$relationships)) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(workflow, "$relationships"),
        detail = "Dataset `relationships` must be an array."
      )
    } else {
      for (i in seq_along(model$relationships)) {
        rel <- model$relationships[[i]]
        rloc <- paste0(workflow, "$relationships[", i, "]")
        issues <- c(
          issues,
          evolution_check_keys(
            rel,
            EVOLUTION_EXPORT_KEYS$relationship,
            rloc
          )
        )
        if (!evolution_is_object(rel)) {
          next
        }
        valid_pairs <- evolution_is_array(rel$pairs) &&
          length(rel$pairs) > 0L &&
          all(vapply(
            rel$pairs,
            \(p) {
              evolution_is_object(p) &&
                evolution_is_column_ref(p$left) &&
                evolution_is_column_ref(p$right)
            },
            logical(1)
          ))
        if (!valid_pairs) {
          issues[[length(issues) + 1L]] <- list(
            code = "format_shape_changed",
            location = paste0(rloc, "$pairs"),
            detail = "Relationship `pairs` must be a nonempty array of {left, right} column references."
          )
        }
        if (!is.null(rel$aliases)) {
          valid_aliases <- evolution_is_array(rel$aliases) &&
            all(vapply(
              rel$aliases,
              \(a) {
                evolution_is_object(a) &&
                  evolution_is_scalar_text(a$name) &&
                  evolution_is_scalar_text(a$table)
              },
              logical(1)
            ))
          if (!valid_aliases) {
            issues[[length(issues) + 1L]] <- list(
              code = "format_shape_changed",
              location = paste0(rloc, "$aliases"),
              detail = "Relationship `aliases` must be an array of {name, table} objects."
            )
          }
        }
        if (
          !is.null(rel$conflicts) && !evolution_is_string_array(rel$conflicts)
        ) {
          issues[[length(issues) + 1L]] <- list(
            code = "format_shape_changed",
            location = paste0(rloc, "$conflicts"),
            detail = "Relationship `conflicts` must be an array of strings."
          )
        }
      }
    }
  }

  if (evolution_is_object(model) && !is.null(model$glossary)) {
    if (!evolution_is_array(model$glossary)) {
      issues[[length(issues) + 1L]] <- list(
        code = "format_shape_changed",
        location = paste0(workflow, "$glossary"),
        detail = "Dataset `glossary` must be an array."
      )
    } else {
      for (i in seq_along(model$glossary)) {
        entry <- model$glossary[[i]]
        gloc <- paste0(workflow, "$glossary[", i, "]")
        issues <- c(
          issues,
          evolution_check_keys(
            entry,
            EVOLUTION_EXPORT_KEYS$glossary,
            gloc
          )
        )
        if (
          evolution_is_object(entry) &&
            (!evolution_is_scalar_text(entry$term) ||
              !evolution_is_scalar_text(entry$definition))
        ) {
          issues[[length(issues) + 1L]] <- list(
            code = "format_shape_changed",
            location = gloc,
            detail = "Glossary entries must contain nonempty string `term` and `definition`."
          )
        }
      }
    }
  }

  blocking_codes <- c(
    "format_missing_version",
    "format_invalid_version",
    "format_unsupported_version",
    "format_shape_changed",
    "format_profile_data_present"
  )
  codes <- vapply(issues, \(x) x$code, character(1))
  list(
    version = version,
    supported = !any(codes %in% blocking_codes),
    issues = issues
  )
}

# Inspect a retained vocabulary release through Graft's public API -------------

evolution_inspect_release <- function(store, release, cli_revision = NULL) {
  verified <- graft::graft_read_vocabulary(store, release)
  selection <- S7::prop(verified, "selection")
  root_ref <- S7::prop(selection, "roots")[[1L]]
  root_art <- graft::graft_read(store, root_ref)
  root_payload <- evolution_parse_json_bytes(
    S7::prop(root_art, "bytes"),
    "vocabulary release root"
  )
  if (!identical(root_payload$format, "graft-vocabulary-release/1")) {
    evolution_abort("Unsupported vocabulary release root format.")
  }

  refs <- root_payload$references
  to_ref <- function(x) {
    graft::ArtifactRef(id = x$id, revision = x$revision)
  }
  bindings_ref <- to_ref(refs$bindings)
  vocabulary_ref <- to_ref(refs$vocabulary)
  context_ref <- to_ref(refs$context)

  bindings_art <- graft::graft_read(store, bindings_ref)
  vocab_art <- graft::graft_read(store, vocabulary_ref)
  companion <- S7::prop(verified, "bindings")

  workflows <- vapply(companion$dictionaries, \(d) d$workflow, character(1))
  if (anyDuplicated(workflows)) {
    evolution_abort("Release contains duplicate workflow names.")
  }

  dictionaries <- vector("list", length(workflows))
  names(dictionaries) <- workflows
  workflow_by_dict_id <- stats::setNames(
    workflows,
    vapply(companion$dictionaries, \(d) d$id, character(1))
  )

  for (i in seq_along(workflows)) {
    meta <- companion$dictionaries[[i]]
    dref <- refs$dictionaries[[i]]
    source_ref <- to_ref(dref$source)
    export_ref <- to_ref(dref$export)
    source_art <- graft::graft_read(store, source_ref)
    export_art <- graft::graft_read(store, export_ref)
    export_obj <- evolution_parse_json_bytes(
      S7::prop(export_art, "bytes"),
      paste0("export for ", meta$workflow)
    )
    format_check <- evolution_check_export_format(
      export_obj$model,
      meta$workflow
    )
    dictionaries[[meta$workflow]] <- list(
      id = meta$id,
      workflow = meta$workflow,
      path = meta$path,
      source_ref = source_ref,
      source_sha256 = evolution_sha256_bytes(S7::prop(source_art, "bytes")),
      export_ref = export_ref,
      export_sha256 = evolution_sha256_bytes(S7::prop(export_art, "bytes")),
      model_sha256 = evolution_sha256_value(export_obj$model),
      export_format_version = format_check$version,
      format = format_check,
      package_version = export_obj$package_version,
      binary_sha256 = export_obj$binary_sha256,
      cli_revision = cli_revision,
      evidence = export_obj$evidence,
      model = export_obj$model
    )
  }

  list(
    release = companion$release,
    vocabulary_release = S7::prop(verified, "vocabulary")$release,
    selection_id = S7::prop(selection, "id"),
    selection = selection,
    root_ref = root_ref,
    bindings_ref = bindings_ref,
    vocabulary_ref = vocabulary_ref,
    context_ref = context_ref,
    bindings_sha256 = evolution_sha256_bytes(S7::prop(bindings_art, "bytes")),
    vocabulary_sha256 = evolution_sha256_bytes(S7::prop(vocab_art, "bytes")),
    workflow_by_dict_id = workflow_by_dict_id,
    vocabulary = S7::prop(verified, "vocabulary"),
    bindings = companion,
    dictionaries = dictionaries
  )
}

# Normalize upstream data-dict export-spec structures --------------------------

evolution_normalize_strings <- function(x, sort_values = FALSE) {
  if (is.null(x) || !length(x)) {
    return(character())
  }
  out <- vapply(x, as.character, character(1))
  if (isTRUE(sort_values)) {
    out <- sort(unique(out), method = "radix")
  }
  out
}

evolution_normalize_translations <- function(translations) {
  if (is.null(translations) || !length(translations)) {
    return(list())
  }
  targets <- vapply(translations, \(t) t$target, character(1))
  ord <- order(targets, method = "radix")
  out <- lapply(translations[ord], function(t) {
    list(
      target = t$target,
      code = t$code,
      error = t$error,
      notes = evolution_normalize_strings(t$notes, sort_values = FALSE)
    )
  })
  stats::setNames(out, targets[ord])
}

evolution_normalize_assertion <- function(item) {
  expr_part <- list(
    expression = item$expression,
    language = item$language,
    canonical = item$canonical,
    fidelity = item$fidelity,
    notes = evolution_normalize_strings(item$notes, sort_values = FALSE),
    columns = evolution_normalize_strings(item$columns, sort_values = FALSE),
    definitions = evolution_normalize_strings(
      item$definitions,
      sort_values = FALSE
    ),
    translations = evolution_normalize_translations(item$translations)
  )
  meta_part <- list(description = item$description)
  list(
    key = evolution_sha256_value(expr_part),
    expression = expr_part,
    meta = meta_part
  )
}

evolution_normalize_definition <- function(def) {
  list(
    name = def$name,
    expression = list(
      expression = def$expression,
      language = def$language,
      canonical = def$canonical,
      fidelity = def$fidelity,
      notes = evolution_normalize_strings(def$notes, sort_values = FALSE),
      kind = def$kind,
      type = def$type,
      columns = evolution_normalize_strings(def$columns, sort_values = FALSE),
      definitions = evolution_normalize_strings(
        def$definitions,
        sort_values = FALSE
      ),
      translations = evolution_normalize_translations(def$translations)
    ),
    meta = list(
      label = def$label,
      description = def$description,
      details = def$details,
      todo = def$todo
    )
  )
}

evolution_normalize_column_ref <- function(ref) {
  if (is.null(ref)) {
    return(NULL)
  }
  list(table = ref$table, column = ref$column)
}

evolution_normalize_column <- function(col) {
  ref_by <- if (is.null(col$referenced_by) || !length(col$referenced_by)) {
    character()
  } else {
    sort(
      vapply(
        col$referenced_by,
        \(r) paste0(r$table, ".", r$column),
        character(1)
      ),
      method = "radix"
    )
  }
  assertions <- if (is.null(col$assertions)) {
    list()
  } else {
    lapply(col$assertions, evolution_normalize_assertion)
  }
  fields <- if (is.null(col$fields) || !length(col$fields)) {
    list()
  } else {
    fnames <- vapply(col$fields, \(f) f$name, character(1))
    ord <- order(fnames, method = "radix")
    stats::setNames(
      lapply(col$fields[ord], evolution_normalize_column),
      fnames[ord]
    )
  }
  list(
    name = col$name,
    structural = list(
      type = col$type,
      constraints = evolution_normalize_strings(
        col$constraints,
        sort_values = TRUE
      ),
      display = col$display,
      units = col$units,
      time_zone = col$time_zone,
      range = evolution_canonical_value(col$range),
      values = evolution_normalize_strings(col$values, sort_values = FALSE),
      references = evolution_normalize_column_ref(col$references),
      referenced_by = ref_by,
      fields = fields
    ),
    meta = list(
      label = col$label,
      description = col$description,
      details = col$details,
      todo = col$todo,
      examples = evolution_canonical_value(col$examples),
      value_labels = evolution_canonical_value(col$value_labels)
    ),
    assertions = assertions
  )
}

evolution_relationship_key <- function(rel) {
  pairs <- vapply(
    rel$pairs,
    \(p) {
      paste0(
        p$left$table,
        ".",
        p$left$column,
        "=",
        p$right$table,
        ".",
        p$right$column
      )
    },
    character(1)
  )
  paste(sort(pairs, method = "radix"), collapse = " & ")
}

evolution_normalize_relationship <- function(rel) {
  key <- evolution_relationship_key(rel)
  aliases <- if (is.null(rel$aliases) || !length(rel$aliases)) {
    character()
  } else {
    sort(
      vapply(rel$aliases, \(a) paste0(a$name, ":", a$table), character(1)),
      method = "radix"
    )
  }
  list(
    key = key,
    structural = list(
      pairs = key,
      cardinality = rel$cardinality,
      declared_cardinality = rel$declared_cardinality,
      join = rel$join,
      aliases = aliases,
      conflicts = evolution_normalize_strings(rel$conflicts, sort_values = TRUE)
    ),
    meta = list(
      description = rel$description,
      todo = rel$todo
    )
  )
}

evolution_normalize_dictionary <- function(model) {
  tables <- list()
  for (tbl in model$tables) {
    col_names <- vapply(tbl$columns, \(c) c$name, character(1))
    cols <- stats::setNames(
      lapply(tbl$columns, evolution_normalize_column),
      col_names
    )
    defs <- if (is.null(tbl$definitions) || !length(tbl$definitions)) {
      list()
    } else {
      dnames <- vapply(tbl$definitions, \(d) d$name, character(1))
      stats::setNames(
        lapply(tbl$definitions, evolution_normalize_definition),
        dnames
      )
    }
    constraints <- if (is.null(tbl$constraints) || !length(tbl$constraints)) {
      list()
    } else {
      lapply(tbl$constraints, evolution_normalize_assertion)
    }
    tables[[tbl$name]] <- list(
      name = tbl$name,
      meta = list(
        label = tbl$label,
        description = tbl$description,
        details = tbl$details,
        todo = tbl$todo,
        origin = tbl$origin,
        source = evolution_canonical_value(tbl$source)
      ),
      columns = cols,
      constraints = constraints,
      definitions = defs
    )
  }

  rels <- list()
  if (!is.null(model$relationships) && length(model$relationships)) {
    norm_rels <- lapply(model$relationships, evolution_normalize_relationship)
    rels <- stats::setNames(
      norm_rels,
      vapply(norm_rels, \(r) r$key, character(1))
    )
  }

  glossary <- list()
  if (!is.null(model$glossary) && length(model$glossary)) {
    terms <- vapply(model$glossary, \(g) g$term, character(1))
    glossary <- stats::setNames(
      lapply(model$glossary, \(g) g$definition),
      terms
    )
  }

  list(
    format_version = model[["$version"]],
    meta = list(
      name = model$name,
      label = model$label,
      description = model$description,
      details = model$details,
      todo = model$todo,
      origin = model$origin,
      learn_more = model$learn_more,
      version = evolution_canonical_value(model$version)
    ),
    tables = tables,
    relationships = rels,
    glossary = glossary
  )
}

# Separated 6-dimension comparison ---------------------------------------------

evolution_compare_meta_fields <- function(
  from_meta,
  to_meta,
  workflow,
  scope,
  target
) {
  out <- list()
  fields <- union(names(from_meta), names(to_meta))
  for (field in fields) {
    before <- from_meta[[field]]
    after <- to_meta[[field]]
    if (!identical(before, after)) {
      out[[length(out) + 1L]] <- list(
        kind = paste0(scope, "_metadata_changed"),
        workflow = workflow,
        target = target,
        field = field,
        from = before,
        to = after
      )
    }
  }
  out
}

evolution_compare_assertions <- function(
  from_list,
  to_list,
  workflow,
  target,
  kind_prefix
) {
  expr_changes <- list()
  meta_changes <- list()
  unsupported <- list()

  from_keys <- vapply(from_list, \(a) a$key, character(1))
  to_keys <- vapply(to_list, \(a) a$key, character(1))
  from_map <- stats::setNames(from_list, from_keys)
  to_map <- stats::setNames(to_list, to_keys)

  shared <- intersect(from_keys, to_keys)
  removed <- setdiff(from_keys, to_keys)
  added <- setdiff(to_keys, from_keys)

  for (k in shared) {
    if (!identical(from_map[[k]]$meta, to_map[[k]]$meta)) {
      meta_changes[[length(meta_changes) + 1L]] <- list(
        kind = paste0(kind_prefix, "_metadata_changed"),
        workflow = workflow,
        target = target,
        expression = from_map[[k]]$expression$expression,
        from = from_map[[k]]$meta$description,
        to = to_map[[k]]$meta$description
      )
    }
  }

  if (length(removed) && length(added)) {
    expr_changes[[length(expr_changes) + 1L]] <- list(
      kind = paste0(kind_prefix, "_expression_changed"),
      workflow = workflow,
      target = target,
      compatibility = "review_required",
      removed = unname(lapply(from_map[removed], \(a) a$expression)),
      added = unname(lapply(to_map[added], \(a) a$expression))
    )
    unsupported[[length(unsupported) + 1L]] <- list(
      code = "expression_semantics_not_parsed",
      workflow = workflow,
      target = target,
      reason = paste0(
        "Constraint/assertion expressions changed on ",
        target,
        "; Graft compares normalized upstream records without parsing ",
        "expressions or proving semantic equivalence."
      )
    )
  } else {
    for (k in removed) {
      expr_changes[[length(expr_changes) + 1L]] <- list(
        kind = paste0(kind_prefix, "_removed"),
        workflow = workflow,
        target = target,
        compatibility = "review_required",
        from = from_map[[k]]$expression
      )
    }
    for (k in added) {
      expr_changes[[length(expr_changes) + 1L]] <- list(
        kind = paste0(kind_prefix, "_added"),
        workflow = workflow,
        target = target,
        compatibility = "review_required",
        to = to_map[[k]]$expression
      )
    }
    if (length(removed) || length(added)) {
      unsupported[[length(unsupported) + 1L]] <- list(
        code = "expression_semantics_not_parsed",
        workflow = workflow,
        target = target,
        reason = paste0(
          "Constraint/assertion set changed on ",
          target,
          "; Graft does not evaluate whether existing rows satisfy the rule."
        )
      )
    }
  }

  list(
    expression = expr_changes,
    metadata = meta_changes,
    unsupported = unsupported
  )
}

evolution_compare_dictionary <- function(from_dict, to_dict) {
  wf <- from_dict$workflow
  provenance <- list()
  export_format <- list()
  structural <- list()
  metadata <- list()
  expression <- list()
  unsupported <- list()

  source_changed <- !identical(from_dict$source_sha256, to_dict$source_sha256)
  export_changed <- !identical(from_dict$export_sha256, to_dict$export_sha256)
  model_changed <- !identical(from_dict$model_sha256, to_dict$model_sha256)

  prov_changed <- !identical(
    from_dict$package_version,
    to_dict$package_version
  ) ||
    !identical(from_dict$binary_sha256, to_dict$binary_sha256) ||
    !identical(from_dict$cli_revision, to_dict$cli_revision) ||
    !identical(
      evolution_canonical_value(from_dict$evidence),
      evolution_canonical_value(to_dict$evidence)
    )

  if (prov_changed) {
    provenance[[length(provenance) + 1L]] <- list(
      kind = if (!source_changed) {
        "producer_rebuild_unchanged_source"
      } else {
        "producer_provenance_changed"
      },
      workflow = wf,
      source_changed = source_changed,
      export_changed = export_changed,
      model_changed = model_changed,
      from = list(
        package_version = from_dict$package_version,
        binary_sha256 = from_dict$binary_sha256,
        cli_revision = from_dict$cli_revision,
        source_sha256 = from_dict$source_sha256,
        export_sha256 = from_dict$export_sha256
      ),
      to = list(
        package_version = to_dict$package_version,
        binary_sha256 = to_dict$binary_sha256,
        cli_revision = to_dict$cli_revision,
        source_sha256 = to_dict$source_sha256,
        export_sha256 = to_dict$export_sha256
      )
    )
  }

  # Separate export-format drift from changes in dictionary meaning.
  version_changed <- !identical(
    from_dict$export_format_version,
    to_dict$export_format_version
  )
  if (version_changed) {
    export_format[[length(export_format) + 1L]] <- list(
      kind = "export_format_version_changed",
      workflow = wf,
      from = from_dict$export_format_version,
      to = to_dict$export_format_version,
      source_changed = source_changed
    )
  }
  for (issue in from_dict$format$issues) {
    export_format[[length(export_format) + 1L]] <- c(
      list(kind = issue$code, workflow = wf, release_side = "from"),
      issue[setdiff(names(issue), "code")]
    )
  }
  for (issue in to_dict$format$issues) {
    export_format[[length(export_format) + 1L]] <- c(
      list(kind = issue$code, workflow = wf, release_side = "to"),
      issue[setdiff(names(issue), "code")]
    )
  }
  if (!source_changed && model_changed) {
    export_format[[length(export_format) + 1L]] <- list(
      kind = "export_output_changed_for_identical_source",
      workflow = wf,
      from_model_sha256 = from_dict$model_sha256,
      to_model_sha256 = to_dict$model_sha256
    )
  }

  unknown_issues <- Filter(
    \(x) identical(x$kind, "format_unknown_keys"),
    export_format
  )
  for (u in unknown_issues) {
    unsupported[[length(unsupported) + 1L]] <- list(
      code = "export_format_unknown_keys",
      workflow = wf,
      target = u$location,
      reason = paste0(
        u$detail,
        "; unrecognized keys are reported under export_format and not ",
        "interpreted as dictionary meaning."
      )
    )
  }

  format_blocked <- version_changed ||
    !isTRUE(from_dict$format$supported) ||
    !isTRUE(to_dict$format$supported)

  if (format_blocked) {
    unsupported[[length(unsupported) + 1L]] <- list(
      code = "export_format_changed",
      workflow = wf,
      target = wf,
      reason = paste0(
        "Export format version or structure is unsupported or changed (",
        as.character(evolution_or(
          from_dict$export_format_version,
          "<missing>"
        )),
        " -> ",
        as.character(evolution_or(to_dict$export_format_version, "<missing>")),
        "); semantic diff is withheld until the export format change is reviewed."
      )
    )
    return(list(
      build_provenance = provenance,
      export_format = export_format,
      structural = structural,
      metadata = metadata,
      expression = expression,
      unsupported = unsupported
    ))
  }

  # Identical normalized model means zero dictionary-meaning changes (for
  # example, a CLI rebuild with identical export output).
  if (!model_changed) {
    return(list(
      build_provenance = provenance,
      export_format = export_format,
      structural = structural,
      metadata = metadata,
      expression = expression,
      unsupported = unsupported
    ))
  }

  from_norm <- evolution_normalize_dictionary(from_dict$model)
  to_norm <- evolution_normalize_dictionary(to_dict$model)

  metadata <- c(
    metadata,
    evolution_compare_meta_fields(
      from_norm$meta,
      to_norm$meta,
      workflow = wf,
      scope = "dataset",
      target = wf
    )
  )

  # Glossary edits belong to metadata.
  all_terms <- evolution_sorted_names(union(
    names(from_norm$glossary),
    names(to_norm$glossary)
  ))
  for (term in all_terms) {
    before <- from_norm$glossary[[term]]
    after <- to_norm$glossary[[term]]
    if (is.null(before)) {
      metadata[[length(metadata) + 1L]] <- list(
        kind = "glossary_term_added",
        workflow = wf,
        target = paste0(wf, ":glossary:", term),
        to = after
      )
    } else if (is.null(after)) {
      metadata[[length(metadata) + 1L]] <- list(
        kind = "glossary_term_removed",
        workflow = wf,
        target = paste0(wf, ":glossary:", term),
        from = before
      )
    } else if (!identical(before, after)) {
      metadata[[length(metadata) + 1L]] <- list(
        kind = "glossary_term_changed",
        workflow = wf,
        target = paste0(wf, ":glossary:", term),
        from = before,
        to = after
      )
    }
  }

  # Tables.
  from_tables <- evolution_sorted_names(names(from_norm$tables))
  to_tables <- evolution_sorted_names(names(to_norm$tables))
  for (tname in evolution_sorted_names(setdiff(to_tables, from_tables))) {
    structural[[length(structural) + 1L]] <- list(
      kind = "table_added",
      workflow = wf,
      target = tname,
      compatibility = "additive",
      columns = names(to_norm$tables[[tname]]$columns)
    )
  }
  for (tname in evolution_sorted_names(setdiff(from_tables, to_tables))) {
    structural[[length(structural) + 1L]] <- list(
      kind = "table_removed",
      workflow = wf,
      target = tname,
      compatibility = "breaking",
      columns = names(from_norm$tables[[tname]]$columns)
    )
  }

  for (tname in evolution_sorted_names(intersect(from_tables, to_tables))) {
    ft <- from_norm$tables[[tname]]
    tt <- to_norm$tables[[tname]]
    metadata <- c(
      metadata,
      evolution_compare_meta_fields(
        ft$meta,
        tt$meta,
        workflow = wf,
        scope = "table",
        target = tname
      )
    )

    fcols <- evolution_sorted_names(names(ft$columns))
    tcols <- evolution_sorted_names(names(tt$columns))
    added_cols <- evolution_sorted_names(setdiff(tcols, fcols))
    removed_cols <- evolution_sorted_names(setdiff(fcols, tcols))

    for (cname in added_cols) {
      col <- tt$columns[[cname]]
      required_new <- any(
        col$structural$constraints %in% c("required", "primary_key")
      )
      structural[[length(structural) + 1L]] <- list(
        kind = "column_added",
        workflow = wf,
        target = paste0(tname, ".", cname),
        compatibility = if (required_new) "breaking" else "additive",
        type = col$structural$type,
        constraints = col$structural$constraints,
        display = col$structural$display
      )
    }
    for (cname in removed_cols) {
      col <- ft$columns[[cname]]
      structural[[length(structural) + 1L]] <- list(
        kind = "column_removed",
        workflow = wf,
        target = paste0(tname, ".", cname),
        compatibility = "breaking",
        type = col$structural$type,
        constraints = col$structural$constraints
      )
    }
    if (length(removed_cols) && length(added_cols)) {
      unsupported[[length(unsupported) + 1L]] <- list(
        code = "rename_not_inferred",
        workflow = wf,
        target = tname,
        removed = removed_cols,
        added = added_cols,
        reason = paste0(
          "Table `",
          tname,
          "` both removed (",
          paste(removed_cols, collapse = ", "),
          ") and added (",
          paste(added_cols, collapse = ", "),
          ") columns; Graft does not infer a lossless rename without an ",
          "explicit migration contract."
        )
      )
    }

    for (cname in evolution_sorted_names(intersect(fcols, tcols))) {
      fc <- ft$columns[[cname]]
      tc <- tt$columns[[cname]]
      target <- paste0(tname, ".", cname)

      metadata <- c(
        metadata,
        evolution_compare_meta_fields(
          fc$meta,
          tc$meta,
          workflow = wf,
          scope = "column",
          target = target
        )
      )

      fs <- fc$structural
      ts <- tc$structural
      if (!identical(fs$type, ts$type)) {
        structural[[length(structural) + 1L]] <- list(
          kind = "column_type_changed",
          workflow = wf,
          target = target,
          compatibility = "breaking",
          from = fs$type,
          to = ts$type
        )
        unsupported[[length(unsupported) + 1L]] <- list(
          code = "implicit_coercion_unsupported",
          workflow = wf,
          target = target,
          reason = paste0(
            "Column `",
            target,
            "` changed type from `",
            fs$type,
            "` to `",
            ts$type,
            "`; reopening an existing Graft store never implicitly coerces ",
            "historical values."
          )
        )
      }
      if (!identical(fs$constraints, ts$constraints)) {
        added_c <- setdiff(ts$constraints, fs$constraints)
        removed_c <- setdiff(fs$constraints, ts$constraints)
        structural[[length(structural) + 1L]] <- list(
          kind = "column_constraints_changed",
          workflow = wf,
          target = target,
          compatibility = if (length(added_c)) {
            "breaking"
          } else {
            "review_required"
          },
          added = added_c,
          removed = removed_c,
          from = fs$constraints,
          to = ts$constraints
        )
      }
      if (!identical(fs$display, ts$display)) {
        direction <- if (identical(ts$display, "restricted")) {
          "tightened"
        } else if (identical(fs$display, "restricted")) {
          "loosened"
        } else {
          "changed"
        }
        structural[[length(structural) + 1L]] <- list(
          kind = "column_display_changed",
          workflow = wf,
          target = target,
          compatibility = "policy_sensitive",
          direction = direction,
          grants_access = FALSE,
          from = fs$display,
          to = ts$display
        )
      }
      if (!identical(fs$units, ts$units)) {
        structural[[length(structural) + 1L]] <- list(
          kind = "column_units_changed",
          workflow = wf,
          target = target,
          compatibility = "breaking",
          from = fs$units,
          to = ts$units
        )
      }
      if (!identical(fs$time_zone, ts$time_zone)) {
        structural[[length(structural) + 1L]] <- list(
          kind = "column_time_zone_changed",
          workflow = wf,
          target = target,
          compatibility = "breaking",
          from = fs$time_zone,
          to = ts$time_zone
        )
      }
      if (!identical(fs$range, ts$range) && identical(fs$type, ts$type)) {
        structural[[length(structural) + 1L]] <- list(
          kind = "column_range_changed",
          workflow = wf,
          target = target,
          compatibility = "review_required",
          from = fs$range,
          to = ts$range
        )
      }
      if (!identical(fs$values, ts$values) && identical(fs$type, ts$type)) {
        added_v <- setdiff(ts$values, fs$values)
        removed_v <- setdiff(fs$values, ts$values)
        structural[[length(structural) + 1L]] <- list(
          kind = "column_enum_values_changed",
          workflow = wf,
          target = target,
          compatibility = if (length(removed_v)) {
            "breaking"
          } else if (length(added_v)) {
            "additive"
          } else {
            "compatible"
          },
          added = added_v,
          removed = removed_v,
          from = fs$values,
          to = ts$values
        )
      }
      if (!identical(fs$references, ts$references)) {
        structural[[length(structural) + 1L]] <- list(
          kind = "column_reference_changed",
          workflow = wf,
          target = target,
          compatibility = "breaking",
          from = fs$references,
          to = ts$references
        )
      }
      if (!identical(fs$fields, ts$fields)) {
        structural[[length(structural) + 1L]] <- list(
          kind = "column_nested_fields_changed",
          workflow = wf,
          target = target,
          compatibility = "review_required"
        )
      }

      col_assert_diff <- evolution_compare_assertions(
        fc$assertions,
        tc$assertions,
        workflow = wf,
        target = target,
        kind_prefix = "column_assertion"
      )
      expression <- c(expression, col_assert_diff$expression)
      metadata <- c(metadata, col_assert_diff$metadata)
      unsupported <- c(unsupported, col_assert_diff$unsupported)
    }

    # Table-level constraints (assertions).
    tbl_assert_diff <- evolution_compare_assertions(
      ft$constraints,
      tt$constraints,
      workflow = wf,
      target = tname,
      kind_prefix = "table_constraint"
    )
    expression <- c(expression, tbl_assert_diff$expression)
    metadata <- c(metadata, tbl_assert_diff$metadata)
    unsupported <- c(unsupported, tbl_assert_diff$unsupported)

    # Table-level definitions (expressions compared as normalized upstream
    # records, without parsing or compiling expressions).
    fdefs <- evolution_sorted_names(names(ft$definitions))
    tdefs <- evolution_sorted_names(names(tt$definitions))
    if (length(fdefs) || length(tdefs)) {
      changed_any_def <- FALSE
      for (dname in evolution_sorted_names(setdiff(tdefs, fdefs))) {
        changed_any_def <- TRUE
        expression[[length(expression) + 1L]] <- list(
          kind = "definition_added",
          workflow = wf,
          target = paste0(tname, "$", dname),
          compatibility = "review_required",
          to = tt$definitions[[dname]]$expression
        )
      }
      for (dname in evolution_sorted_names(setdiff(fdefs, tdefs))) {
        changed_any_def <- TRUE
        expression[[length(expression) + 1L]] <- list(
          kind = "definition_removed",
          workflow = wf,
          target = paste0(tname, "$", dname),
          compatibility = "breaking",
          from = ft$definitions[[dname]]$expression
        )
      }
      for (dname in evolution_sorted_names(intersect(fdefs, tdefs))) {
        fd <- ft$definitions[[dname]]
        td <- tt$definitions[[dname]]
        dtarget <- paste0(tname, "$", dname)
        metadata <- c(
          metadata,
          evolution_compare_meta_fields(
            fd$meta,
            td$meta,
            workflow = wf,
            scope = "definition",
            target = dtarget
          )
        )
        if (!identical(fd$expression, td$expression)) {
          changed_any_def <- TRUE
          changed_fields <- names(fd$expression)[vapply(
            names(fd$expression),
            \(fld) !identical(fd$expression[[fld]], td$expression[[fld]]),
            logical(1)
          )]
          expression[[length(expression) + 1L]] <- list(
            kind = "definition_changed",
            workflow = wf,
            target = dtarget,
            compatibility = "review_required",
            changed_fields = changed_fields,
            from = fd$expression,
            to = td$expression
          )
          unsupported[[length(unsupported) + 1L]] <- list(
            code = "expression_semantics_not_parsed",
            workflow = wf,
            target = dtarget,
            reason = paste0(
              "Definition `",
              dtarget,
              "` changed (",
              paste(changed_fields, collapse = ", "),
              "); Graft compares normalized upstream records without parsing ",
              "expressions or proving semantic equivalence."
            )
          )
        }
      }
      if (changed_any_def) {
        unsupported[[length(unsupported) + 1L]] <- list(
          code = "lossy_definition_kind_grain",
          workflow = wf,
          target = tname,
          reason = paste0(
            "Upstream export-spec 0.1.0 collapses scalar/aggregate into ",
            "`kind = \"metric\"` and row/mixed into `kind = \"derived\"`; ",
            "grain changes on `",
            tname,
            "` require explicit upstream grain metadata (proposed under #65)."
          )
        )
      }
    }
  }

  # Relationships.
  frels <- evolution_sorted_names(names(from_norm$relationships))
  trels <- evolution_sorted_names(names(to_norm$relationships))
  for (rkey in evolution_sorted_names(setdiff(trels, frels))) {
    structural[[length(structural) + 1L]] <- list(
      kind = "relationship_added",
      workflow = wf,
      target = rkey,
      compatibility = "review_required",
      to = to_norm$relationships[[rkey]]$structural
    )
  }
  for (rkey in evolution_sorted_names(setdiff(frels, trels))) {
    structural[[length(structural) + 1L]] <- list(
      kind = "relationship_removed",
      workflow = wf,
      target = rkey,
      compatibility = "breaking",
      from = from_norm$relationships[[rkey]]$structural
    )
  }
  for (rkey in evolution_sorted_names(intersect(frels, trels))) {
    fr <- from_norm$relationships[[rkey]]
    tr <- to_norm$relationships[[rkey]]
    if (!identical(fr$structural, tr$structural)) {
      structural[[length(structural) + 1L]] <- list(
        kind = "relationship_changed",
        workflow = wf,
        target = rkey,
        compatibility = "breaking",
        from = fr$structural,
        to = tr$structural
      )
    }
    metadata <- c(
      metadata,
      evolution_compare_meta_fields(
        fr$meta,
        tr$meta,
        workflow = wf,
        scope = "relationship",
        target = rkey
      )
    )
  }

  list(
    build_provenance = provenance,
    export_format = export_format,
    structural = structural,
    metadata = metadata,
    expression = expression,
    unsupported = unsupported
  )
}

evolution_compare_vocabulary_and_bindings <- function(from_rel, to_rel) {
  metadata <- list()
  bindings <- list()
  unsupported <- list()

  # Vocabulary terms.
  index_terms <- function(terms) {
    stats::setNames(terms, vapply(terms, \(t) t$id, character(1)))
  }
  ft <- index_terms(from_rel$vocabulary$terms)
  tt <- index_terms(to_rel$vocabulary$terms)

  for (tid in evolution_sorted_names(setdiff(names(tt), names(ft)))) {
    bindings[[length(bindings) + 1L]] <- list(
      kind = "term_added",
      workflow = "shared-vocabulary",
      target = tid,
      compatibility = "additive",
      to = tt[[tid]]
    )
  }
  for (tid in evolution_sorted_names(setdiff(names(ft), names(tt)))) {
    bindings[[length(bindings) + 1L]] <- list(
      kind = "term_removed",
      workflow = "shared-vocabulary",
      target = tid,
      compatibility = "breaking",
      from = ft[[tid]]
    )
  }
  for (tid in evolution_sorted_names(intersect(names(ft), names(tt)))) {
    before <- ft[[tid]]
    after <- tt[[tid]]
    if (
      !identical(before$kind, after$kind) ||
        !identical(before$domain, after$domain) ||
        !identical(before$range, after$range)
    ) {
      bindings[[length(bindings) + 1L]] <- list(
        kind = "term_signature_changed",
        workflow = "shared-vocabulary",
        target = tid,
        compatibility = "breaking",
        from = before[intersect(c("kind", "domain", "range"), names(before))],
        to = after[intersect(c("kind", "domain", "range"), names(after))]
      )
    }
    if (!identical(before$definition, after$definition)) {
      metadata[[length(metadata) + 1L]] <- list(
        kind = "vocabulary_term_definition_changed",
        workflow = "shared-vocabulary",
        target = tid,
        from = before$definition,
        to = after$definition
      )
    }
    from_aliases <- evolution_normalize_strings(
      before$aliases,
      sort_values = TRUE
    )
    to_aliases <- evolution_normalize_strings(after$aliases, sort_values = TRUE)
    if (!identical(from_aliases, to_aliases)) {
      metadata[[length(metadata) + 1L]] <- list(
        kind = "vocabulary_term_aliases_changed",
        workflow = "shared-vocabulary",
        target = tid,
        from = from_aliases,
        to = to_aliases
      )
    }
  }

  # Qualified bindings (normalized by workflow instead of dictionary version ID
  # so a dictionary ID bump alone does not fabricate binding diffs).
  normalize_binding <- function(b, wf_map) {
    list(
      id = b$id,
      kind = b$kind,
      workflow = unname(wf_map[[b$dictionary]]),
      table = b$table,
      field = b$field,
      from = b$from,
      to = b$to,
      term = b$term,
      scope = b$scope,
      grain = b$grain,
      condition = b$condition
    )
  }
  fb <- stats::setNames(
    lapply(
      from_rel$bindings$bindings,
      normalize_binding,
      wf_map = from_rel$workflow_by_dict_id
    ),
    vapply(from_rel$bindings$bindings, \(x) x$id, character(1))
  )
  tb <- stats::setNames(
    lapply(
      to_rel$bindings$bindings,
      normalize_binding,
      wf_map = to_rel$workflow_by_dict_id
    ),
    vapply(to_rel$bindings$bindings, \(x) x$id, character(1))
  )

  for (bid in evolution_sorted_names(setdiff(names(tb), names(fb)))) {
    bindings[[length(bindings) + 1L]] <- list(
      kind = "binding_added",
      workflow = tb[[bid]]$workflow,
      target = bid,
      compatibility = "additive",
      to = tb[[bid]]
    )
  }
  for (bid in evolution_sorted_names(setdiff(names(fb), names(tb)))) {
    bindings[[length(bindings) + 1L]] <- list(
      kind = "binding_removed",
      workflow = fb[[bid]]$workflow,
      target = bid,
      compatibility = "breaking",
      from = fb[[bid]]
    )
  }
  for (bid in evolution_sorted_names(intersect(names(fb), names(tb)))) {
    before <- fb[[bid]]
    after <- tb[[bid]]
    if (identical(before, after)) {
      next
    }
    target_changed <- !identical(before$workflow, after$workflow) ||
      !identical(before$table, after$table) ||
      !identical(before$field, after$field) ||
      !identical(before$from, after$from) ||
      !identical(before$to, after$to)
    term_changed <- !identical(before$term, after$term) ||
      !identical(before$kind, after$kind)
    qual_fields <- c("scope", "grain", "condition")
    qual_changed <- any(vapply(
      qual_fields,
      \(q) !identical(before[[q]], after[[q]]),
      logical(1)
    ))
    binding_workflows <- evolution_sorted_names(unique(c(
      before$workflow,
      after$workflow
    )))
    if (target_changed) {
      bindings[[length(bindings) + 1L]] <- list(
        kind = "binding_retargeted",
        workflow = after$workflow,
        workflows = binding_workflows,
        target = bid,
        compatibility = "review_required",
        from = before[c("workflow", "table", "field", "from", "to")],
        to = after[c("workflow", "table", "field", "from", "to")]
      )
      unsupported[[length(unsupported) + 1L]] <- list(
        code = "binding_retarget_not_data_equivalence",
        workflow = after$workflow,
        workflows = binding_workflows,
        target = bid,
        reason = paste0(
          "Binding `",
          bid,
          "` retargeted its bound field; a binding update is a publisher ",
          "claim and does not prove value compatibility or authorize a join."
        )
      )
    }
    if (term_changed) {
      bindings[[length(bindings) + 1L]] <- list(
        kind = "binding_term_changed",
        workflow = after$workflow,
        workflows = binding_workflows,
        target = bid,
        compatibility = "breaking",
        from = before[c("kind", "term")],
        to = after[c("kind", "term")]
      )
    }
    if (qual_changed) {
      bindings[[length(bindings) + 1L]] <- list(
        kind = "binding_qualifier_changed",
        workflow = after$workflow,
        workflows = binding_workflows,
        target = bid,
        compatibility = "review_required",
        from = before[qual_fields],
        to = after[qual_fields]
      )
    }
  }

  # Qualified assertions.
  index_assertions <- function(xs) {
    if (!length(xs)) {
      return(list())
    }
    canonical <- lapply(xs, evolution_canonical_value)
    stats::setNames(canonical, vapply(canonical, \(a) a$id, character(1)))
  }
  fa <- index_assertions(from_rel$bindings$assertions)
  ta <- index_assertions(to_rel$bindings$assertions)
  for (aid in evolution_sorted_names(setdiff(names(ta), names(fa)))) {
    bindings[[length(bindings) + 1L]] <- list(
      kind = "assertion_added",
      workflow = "shared-vocabulary",
      target = aid,
      compatibility = "review_required",
      to = ta[[aid]]
    )
  }
  for (aid in evolution_sorted_names(setdiff(names(fa), names(ta)))) {
    bindings[[length(bindings) + 1L]] <- list(
      kind = "assertion_removed",
      workflow = "shared-vocabulary",
      target = aid,
      compatibility = "review_required",
      from = fa[[aid]]
    )
  }
  for (aid in evolution_sorted_names(intersect(names(fa), names(ta)))) {
    if (!identical(fa[[aid]], ta[[aid]])) {
      bindings[[length(bindings) + 1L]] <- list(
        kind = "assertion_changed",
        workflow = "shared-vocabulary",
        target = aid,
        compatibility = "review_required",
        from = fa[[aid]],
        to = ta[[aid]]
      )
    }
  }

  list(metadata = metadata, bindings = bindings, unsupported = unsupported)
}

evolution_release_summary_record <- function(inspected) {
  list(
    release = inspected$release,
    vocabulary_release = inspected$vocabulary_release,
    selection_id = inspected$selection_id,
    root_ref = evolution_ref_key(inspected$root_ref),
    vocabulary_sha256 = inspected$vocabulary_sha256,
    bindings_sha256 = inspected$bindings_sha256,
    dictionaries = lapply(inspected$dictionaries, function(d) {
      list(
        id = d$id,
        workflow = d$workflow,
        source_ref = evolution_ref_key(d$source_ref),
        source_sha256 = d$source_sha256,
        export_ref = evolution_ref_key(d$export_ref),
        export_sha256 = d$export_sha256,
        model_sha256 = d$model_sha256,
        export_format_version = d$export_format_version,
        package_version = d$package_version,
        binary_sha256 = d$binary_sha256,
        cli_revision = d$cli_revision
      )
    })
  )
}

evolution_collect_dictionary_format_issues <- function(dict, release_side) {
  wf <- dict$workflow
  export_format <- list()
  unsupported <- list()
  for (issue in dict$format$issues) {
    entry <- c(
      list(kind = issue$code, workflow = wf, release_side = release_side),
      issue[setdiff(names(issue), "code")]
    )
    export_format[[length(export_format) + 1L]] <- entry
    if (identical(issue$code, "format_unknown_keys")) {
      unsupported[[length(unsupported) + 1L]] <- list(
        code = "export_format_unknown_keys",
        workflow = wf,
        target = issue$location,
        reason = paste0(
          issue$detail,
          "; unrecognized keys are reported under export_format and not ",
          "interpreted as dictionary meaning."
        )
      )
    }
  }
  if (!isTRUE(dict$format$supported)) {
    unsupported[[length(unsupported) + 1L]] <- list(
      code = "export_format_changed",
      workflow = wf,
      target = wf,
      reason = paste0(
        "Dictionary `",
        wf,
        "` on the `",
        release_side,
        "` release has an unsupported or malformed export format (`",
        as.character(evolution_or(dict$export_format_version, "<missing>")),
        "`)."
      )
    )
  }
  list(export_format = export_format, unsupported = unsupported)
}

evolution_compare_releases <- function(
  store,
  from_release,
  to_release,
  from_cli_revision = NULL,
  to_cli_revision = NULL
) {
  from_rel <- evolution_inspect_release(
    store,
    from_release,
    cli_revision = from_cli_revision
  )
  to_rel <- evolution_inspect_release(
    store,
    to_release,
    cli_revision = to_cli_revision
  )

  build_provenance <- list()
  export_format <- list()
  structural <- list()
  metadata <- list()
  expression <- list()
  bindings <- list()
  unsupported <- list()

  from_wfs <- evolution_sorted_names(names(from_rel$dictionaries))
  to_wfs <- evolution_sorted_names(names(to_rel$dictionaries))

  for (wf in evolution_sorted_names(setdiff(to_wfs, from_wfs))) {
    fmt <- evolution_collect_dictionary_format_issues(
      to_rel$dictionaries[[wf]],
      release_side = "to"
    )
    export_format <- c(export_format, fmt$export_format)
    unsupported <- c(unsupported, fmt$unsupported)
    structural[[length(structural) + 1L]] <- list(
      kind = "workflow_dictionary_added",
      workflow = wf,
      target = wf,
      compatibility = "additive",
      to = to_rel$dictionaries[[wf]]$id
    )
  }
  for (wf in evolution_sorted_names(setdiff(from_wfs, to_wfs))) {
    fmt <- evolution_collect_dictionary_format_issues(
      from_rel$dictionaries[[wf]],
      release_side = "from"
    )
    export_format <- c(export_format, fmt$export_format)
    unsupported <- c(unsupported, fmt$unsupported)
    structural[[length(structural) + 1L]] <- list(
      kind = "workflow_dictionary_removed",
      workflow = wf,
      target = wf,
      compatibility = "breaking",
      from = from_rel$dictionaries[[wf]]$id
    )
  }

  for (wf in evolution_sorted_names(intersect(from_wfs, to_wfs))) {
    diff <- evolution_compare_dictionary(
      from_rel$dictionaries[[wf]],
      to_rel$dictionaries[[wf]]
    )
    build_provenance <- c(build_provenance, diff$build_provenance)
    export_format <- c(export_format, diff$export_format)
    structural <- c(structural, diff$structural)
    metadata <- c(metadata, diff$metadata)
    expression <- c(expression, diff$expression)
    unsupported <- c(unsupported, diff$unsupported)
  }

  vb_diff <- evolution_compare_vocabulary_and_bindings(from_rel, to_rel)
  metadata <- c(metadata, vb_diff$metadata)
  bindings <- c(bindings, vb_diff$bindings)
  unsupported <- c(unsupported, vb_diff$unsupported)

  meaning_changed <- length(structural) > 0L ||
    length(metadata) > 0L ||
    length(expression) > 0L ||
    length(bindings) > 0L
  format_changed <- length(export_format) > 0L
  provenance_changed <- length(build_provenance) > 0L

  list(
    status = "proposed",
    from = evolution_release_summary_record(from_rel),
    to = evolution_release_summary_record(to_rel),
    build_provenance = build_provenance,
    export_format = export_format,
    structural = structural,
    metadata = metadata,
    expression = expression,
    bindings = bindings,
    unsupported = unsupported,
    summary = list(
      build_provenance = length(build_provenance),
      export_format = length(export_format),
      structural = length(structural),
      metadata = length(metadata),
      expression = length(expression),
      bindings = length(bindings),
      unsupported = length(unsupported),
      provenance_changed = provenance_changed,
      format_changed = format_changed,
      meaning_changed = meaning_changed,
      review_required = meaning_changed || format_changed
    ),
    from_inspected = from_rel,
    to_inspected = to_rel
  )
}

# Report affected artifacts, selections, and streams ---------------------------

evolution_item_workflows <- function(item) {
  if (!is.null(item$workflows) && length(item$workflows)) {
    return(as.character(item$workflows))
  }
  if (!is.null(item$workflow)) {
    return(as.character(item$workflow))
  }
  character()
}

evolution_categories_for_workflows <- function(
  comparison,
  workflows,
  include_all_bindings = FALSE
) {
  categories <- c(
    "export_format",
    "build_provenance",
    "structural",
    "metadata",
    "expression",
    "bindings"
  )
  matched <- character()
  for (cat_name in categories) {
    items <- comparison[[cat_name]]
    if (!length(items)) {
      next
    }
    if (identical(cat_name, "bindings") && isTRUE(include_all_bindings)) {
      matched <- c(matched, cat_name)
      next
    }
    has_match <- any(vapply(
      items,
      \(x) any(evolution_item_workflows(x) %in% workflows),
      logical(1)
    ))
    if (has_match) {
      matched <- c(matched, cat_name)
    }
  }
  matched
}

evolution_evaluate_selection_impact <- function(
  selection,
  comparison,
  entry_id,
  kind,
  stream = NULL,
  decision = NULL,
  policy = NULL
) {
  from_rel <- comparison$from_inspected
  to_rel <- comparison$to_inspected
  artifacts <- S7::prop(selection, "artifacts")
  artifact_keys <- vapply(artifacts, evolution_ref_key, character(1))
  roots <- vapply(S7::prop(selection, "roots"), evolution_ref_key, character(1))

  matched_refs <- character()
  matched_workflows <- character()
  include_all_bindings <- FALSE

  root_key <- evolution_ref_key(from_rel$root_ref)
  if (root_key %in% artifact_keys) {
    matched_refs <- c(matched_refs, root_key)
    matched_workflows <- c(
      matched_workflows,
      names(from_rel$dictionaries),
      names(to_rel$dictionaries),
      "shared-vocabulary"
    )
    include_all_bindings <- TRUE
  }
  for (binding_shared_ref in list(
    from_rel$bindings_ref,
    from_rel$context_ref
  )) {
    k <- evolution_ref_key(binding_shared_ref)
    if (k %in% artifact_keys) {
      matched_refs <- c(matched_refs, k)
      matched_workflows <- c(matched_workflows, "shared-vocabulary")
      include_all_bindings <- TRUE
    }
  }
  vocab_key <- evolution_ref_key(from_rel$vocabulary_ref)
  if (vocab_key %in% artifact_keys) {
    matched_refs <- c(matched_refs, vocab_key)
    matched_workflows <- c(matched_workflows, "shared-vocabulary")
  }
  for (wf in names(from_rel$dictionaries)) {
    d <- from_rel$dictionaries[[wf]]
    for (ref in list(d$source_ref, d$export_ref)) {
      k <- evolution_ref_key(ref)
      if (k %in% artifact_keys) {
        matched_refs <- c(matched_refs, k)
        matched_workflows <- c(matched_workflows, wf)
      }
    }
  }

  matched_refs <- unique(matched_refs)
  matched_workflows <- evolution_sorted_names(unique(matched_workflows))
  categories <- evolution_categories_for_workflows(
    comparison,
    matched_workflows,
    include_all_bindings = include_all_bindings
  )
  meaning_cats <- intersect(
    categories,
    c("structural", "metadata", "expression", "bindings")
  )
  format_affected <- "export_format" %in% categories
  provenance_affected <- "build_provenance" %in% categories
  meaning_affected <- length(meaning_cats) > 0L

  action <- if (is.null(decision)) NULL else S7::prop(decision, "action")
  purpose <- if (is.null(decision)) NULL else S7::prop(decision, "purpose")
  decision_id <- if (is.null(decision)) NULL else S7::prop(decision, "id")

  forgotten <- !is.null(policy) &&
    !is.null(stream) &&
    stream %in% evolution_or(policy$forgotten_streams, character())
  denied <- !is.null(policy) &&
    !is.null(stream) &&
    stream %in% evolution_or(policy$denied_streams, character())

  depends_on_old <- length(matched_refs) > 0L
  affected <- depends_on_old && length(categories) > 0L

  disposition <- if (forgotten) {
    "host_forgotten_excluded"
  } else if (denied) {
    "host_denied_excluded"
  } else if (identical(action, "withdraw")) {
    if (depends_on_old) "withdrawn_historical_only" else "withdrawn_unaffected"
  } else if (!depends_on_old || !length(categories)) {
    "unaffected"
  } else if (format_affected) {
    "format_review_required"
  } else if (meaning_affected) {
    "review_required"
  } else {
    "provenance_only"
  }

  list(
    entry_id = entry_id,
    kind = kind,
    stream = stream,
    decision_id = decision_id,
    action = action,
    purpose = purpose,
    selection_id = S7::prop(selection, "id"),
    root_refs = roots,
    depends_on_old_release = depends_on_old,
    affected = affected,
    matched_refs = matched_refs,
    matched_workflows = matched_workflows,
    change_categories = categories,
    meaning_affected = meaning_affected,
    format_affected = format_affected,
    provenance_affected = provenance_affected,
    current_consultation_eligible = !forgotten &&
      !denied &&
      !identical(action, "withdraw"),
    review_disposition = disposition
  )
}

evolution_affected_selections <- function(
  store,
  comparison,
  selections = NULL,
  include_streams = TRUE,
  policy = NULL
) {
  entries <- list()
  forgotten_streams <- if (is.null(policy)) {
    character()
  } else {
    evolution_or(policy$forgotten_streams, character())
  }
  denied_streams <- if (is.null(policy)) {
    character()
  } else {
    evolution_or(policy$denied_streams, character())
  }

  if (isTRUE(include_streams)) {
    heads <- graft::graft_streams(store)
    for (decision in heads) {
      stream <- S7::prop(decision, "stream")
      if (stream %in% forgotten_streams || stream %in% denied_streams) {
        entries[[length(entries) + 1L]] <- list(
          entry_id = paste0("stream:", stream),
          kind = "stream",
          stream = stream,
          decision_id = S7::prop(decision, "id"),
          action = S7::prop(decision, "action"),
          purpose = S7::prop(decision, "purpose"),
          selection_id = S7::prop(decision, "selection"),
          root_refs = character(),
          depends_on_old_release = NA,
          affected = FALSE,
          matched_refs = character(),
          matched_workflows = character(),
          change_categories = character(),
          meaning_affected = FALSE,
          format_affected = FALSE,
          provenance_affected = FALSE,
          current_consultation_eligible = FALSE,
          review_disposition = if (stream %in% forgotten_streams) {
            "host_forgotten_excluded"
          } else {
            "host_denied_excluded"
          }
        )
        next
      }
      selection <- graft::graft_read_selection(
        store,
        S7::prop(decision, "selection")
      )
      entries[[length(entries) + 1L]] <- evolution_evaluate_selection_impact(
        selection = selection,
        comparison = comparison,
        entry_id = paste0("stream:", stream),
        kind = "stream",
        stream = stream,
        decision = decision,
        policy = policy
      )
    }
  }

  if (!is.null(selections) && length(selections)) {
    sel_names <- names(selections)
    if (is.null(sel_names)) {
      sel_names <- paste0("selection-", seq_along(selections))
    }
    for (i in seq_along(selections)) {
      item <- selections[[i]]
      sel_id <- if (S7::S7_inherits(item, graft::ArtifactSelection)) {
        S7::prop(item, "id")
      } else {
        item
      }
      selection <- graft::graft_read_selection(store, sel_id)
      entries[[length(entries) + 1L]] <- evolution_evaluate_selection_impact(
        selection = selection,
        comparison = comparison,
        entry_id = paste0("selection:", sel_names[[i]]),
        kind = "selection",
        stream = NULL,
        decision = NULL,
        policy = policy
      )
    }
  }

  entries
}

evolution_impact_table <- function(affected) {
  if (!length(affected)) {
    return(data.frame(
      entry = character(),
      action = character(),
      workflows = character(),
      categories = character(),
      disposition = character(),
      stringsAsFactors = FALSE
    ))
  }
  data.frame(
    entry = vapply(affected, \(x) x$entry_id, character(1)),
    action = vapply(
      affected,
      \(x) if (is.null(x$action)) "-" else x$action,
      character(1)
    ),
    workflows = vapply(
      affected,
      \(x) paste(x$matched_workflows, collapse = ", "),
      character(1)
    ),
    categories = vapply(
      affected,
      \(x) paste(x$change_categories, collapse = ", "),
      character(1)
    ),
    disposition = vapply(affected, \(x) x$review_disposition, character(1)),
    stringsAsFactors = FALSE
  )
}

evolution_change_table <- function(comparison) {
  categories <- c(
    "export_format",
    "build_provenance",
    "structural",
    "metadata",
    "expression",
    "bindings"
  )
  rows <- list()
  for (cat_name in categories) {
    for (item in comparison[[cat_name]]) {
      rows[[length(rows) + 1L]] <- data.frame(
        dimension = cat_name,
        workflow = evolution_or(item$workflow, ""),
        kind = evolution_or(item$kind, ""),
        target = evolution_or(item$target, ""),
        compatibility = evolution_or(item$compatibility, "-"),
        stringsAsFactors = FALSE
      )
    }
  }
  if (!length(rows)) {
    return(data.frame(
      dimension = character(),
      workflow = character(),
      kind = character(),
      target = character(),
      compatibility = character(),
      stringsAsFactors = FALSE
    ))
  }
  do.call(rbind, rows)
}

# Reusable Tempest + Rill demonstration scenario -------------------------------

evolution_seed_application_store <- function(
  store_path,
  fixture_root,
  mode = c("auto", "live", "recorded")
) {
  mode <- match.arg(mode)
  store <- graft::graft_store(store_path, create = TRUE)

  v1_pub <- evolution_publish_release(
    store,
    file.path(fixture_root, "v1"),
    mode = mode
  )
  v1 <- v1_pub$release
  v1_inspected <- evolution_inspect_release(
    store,
    v1,
    cli_revision = v1_pub$cli_revision
  )
  v1_root <- S7::prop(S7::prop(v1, "selection"), "roots")[[1L]]

  # Tempest evidence shape bound to v1.
  t_source <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "source:paper-1",
      uri = "https://example.org/papers/1",
      title = "Pilot recovery summary",
      access_notes = "Reviewer access only."
    )),
    id = "tempest:source:paper-1",
    media_type = "application/json",
    dependencies = v1_inspected$dictionaries[["tempest-evidence"]]$export_ref
  )
  t_claim_v1 <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "claim:001",
      statement_text = "Synthetic pilot recovered 82 percent.",
      confidence = 0.85,
      status = "active",
      primary_source_id = "source:paper-1"
    )),
    id = "tempest:claim:001",
    media_type = "application/json",
    dependencies = list(t_source, v1_root)
  )
  t_evidence_v1 <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "evidence:001",
      claim_id = "claim:001",
      source_id = "source:paper-1",
      support_type = "supports",
      excerpt = "Recovery reached 82 percent in batch A.",
      page_number = 12L
    )),
    id = "tempest:evidence:001",
    media_type = "application/json",
    dependencies = list(t_claim_v1, t_source)
  )
  t_report_v1 <- graft::graft_save(
    store,
    "Pilot recovery reached 82% (claim:001, confidence 0.85, high_confidence under v1).",
    id = "tempest:report:pilot",
    media_type = "text/plain",
    dependencies = list(t_claim_v1, t_evidence_v1, v1_root)
  )
  tempest_v1_decision <- graft::graft_accept(
    store,
    x = t_report_v1,
    stream = "tempest:pilot",
    expected = NULL,
    key = "tempest-pilot-v1",
    actor = "reviewer:alice",
    reason = "Accepted pilot claim and evidence under dictionary v1.",
    purpose = "research-evidence"
  )

  # Rill interpretation shape bound to v1.
  r_anchor <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "anchor:doc-1:p4",
      document_uri = "https://example.org/docs/1",
      locator = "section:methods/p2",
      private_note = "Personal reading reminder."
    )),
    id = "rill:anchor:doc-1:p4",
    media_type = "application/json",
    dependencies = v1_inspected$dictionaries[["rill-reader"]]$export_ref
  )
  r_interp_v1 <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "interp:001",
      anchor_id = "anchor:doc-1:p4",
      summary = "Sample size limits subgroup inference.",
      stance = "hypothesis",
      confidence_score = 0.75
    )),
    id = "rill:interpretation:001",
    media_type = "application/json",
    dependencies = list(r_anchor, v1_root)
  )
  rill_interp_decision <- graft::graft_accept(
    store,
    x = r_interp_v1,
    stream = "rill:interpretation:doc-1",
    expected = NULL,
    key = "rill-interp-v1",
    actor = "reader:bob",
    reason = "Accepted anchored reader interpretation under dictionary v1.",
    purpose = "reader-context"
  )

  # Rill preference shape bound specifically to rill-reader v1 dictionary.
  r_pref_v1 <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "pref:tone",
      topic = "explanation-depth",
      preference_text = "Show units beside every number.",
      visibility = "private",
      active = TRUE
    )),
    id = "rill:preference:tone",
    media_type = "application/json",
    dependencies = list(
      v1_inspected$dictionaries[["rill-reader"]]$source_ref,
      v1_inspected$dictionaries[["rill-reader"]]$export_ref
    )
  )
  rill_pref_decision <- graft::graft_accept(
    store,
    x = r_pref_v1,
    stream = "rill:preference:tone",
    expected = NULL,
    key = "rill-pref-v1",
    actor = "reader:bob",
    reason = "Accepted reader preference under rill-reader v1.",
    purpose = "reader-preference"
  )

  # Withdrawn Rill stream (must never be resurrected by publishing v2).
  r_withdrawn_ref <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "interp:old",
      anchor_id = "anchor:doc-1:p4",
      summary = "Superseded reading note.",
      stance = "critique",
      confidence_score = 0.4
    )),
    id = "rill:interpretation:old",
    media_type = "application/json",
    dependencies = list(r_anchor, v1_root)
  )
  r_withdrawn_accept <- graft::graft_accept(
    store,
    x = r_withdrawn_ref,
    stream = "rill:interpretation:withdrawn",
    expected = NULL,
    key = "rill-withdrawn-accept",
    actor = "reader:bob",
    reason = "Initial reading note.",
    purpose = "reader-context"
  )
  rill_withdrawn_decision <- graft::graft_withdraw(
    store,
    stream = "rill:interpretation:withdrawn",
    expected = r_withdrawn_accept,
    key = "rill-withdrawn-stop",
    actor = "reader:bob",
    reason = "Reader withdrew this interpretation."
  )

  # Unaffected general note with no dependency on the v1 vocabulary release.
  general_ref <- graft::graft_save(
    store,
    "Weekly lab meeting moved to Thursday.",
    id = "note:meeting",
    media_type = "text/plain"
  )
  general_decision <- graft::graft_accept(
    store,
    x = general_ref,
    stream = "project:general-note",
    expected = NULL,
    key = "general-note-1",
    actor = "reviewer:alice",
    reason = "General team note.",
    purpose = "project-assistance"
  )

  # Publish v2 into the same store. Publication neither coerces nor accepts.
  v2_pub <- evolution_publish_release(
    store,
    file.path(fixture_root, "v2"),
    mode = mode
  )

  list(
    store_path = store_path,
    store = store,
    mode = v1_pub$mode,
    v1 = v1,
    v2 = v2_pub$release,
    v1_cli_revision = v1_pub$cli_revision,
    v2_cli_revision = v2_pub$cli_revision,
    decisions = list(
      tempest_v1 = tempest_v1_decision,
      rill_interp = rill_interp_decision,
      rill_pref = rill_pref_decision,
      rill_withdrawn = rill_withdrawn_decision,
      general = general_decision
    ),
    refs = list(
      tempest_source = t_source,
      tempest_claim_v1 = t_claim_v1,
      tempest_evidence_v1 = t_evidence_v1,
      tempest_report_v1 = t_report_v1,
      rill_anchor = r_anchor,
      rill_interp_v1 = r_interp_v1,
      rill_pref_v1 = r_pref_v1,
      general = general_ref
    )
  )
}

evolution_record_reviewed_correction <- function(scenario) {
  store <- graft::graft_store(scenario$store_path)
  v2_root <- S7::prop(S7::prop(scenario$v2, "selection"), "roots")[[1L]]
  v2_inspected <- evolution_inspect_release(
    store,
    scenario$v2,
    cli_revision = scenario$v2_cli_revision
  )

  source_rev <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "source-rev:001",
      source_id = "source:paper-1",
      content_sha256 = evolution_sha256_bytes(
        S7::prop(
          graft::graft_read(store, scenario$refs$tempest_source),
          "bytes"
        )
      )
    )),
    id = "tempest:source-revision:001",
    media_type = "application/json",
    dependencies = list(
      scenario$refs$tempest_source,
      v2_inspected$dictionaries[["tempest-evidence"]]$export_ref
    )
  )
  claim_v2 <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "claim:001",
      statement_text = "Synthetic pilot recovered 62 percent after audit.",
      confidence = 0.92,
      status = "active",
      primary_source_id = "source:paper-1",
      review_notes = "Rechecked after v2 threshold and source-revision update."
    )),
    id = "tempest:claim:001",
    media_type = "application/json",
    dependencies = list(scenario$refs$tempest_source, v2_root)
  )
  evidence_v2 <- graft::graft_save(
    store,
    evolution_json_string(list(
      id = "evidence:001",
      claim_id = "claim:001",
      source_id = "source-rev:001",
      support_type = "supports",
      evidence_excerpt = "Batch B recorded 62 percent recovery.",
      page_number = "12-14"
    )),
    id = "tempest:evidence:001",
    media_type = "application/json",
    dependencies = list(claim_v2, source_rev)
  )
  report_v2 <- graft::graft_save(
    store,
    "Corrected pilot recovery is 62% (claim:001, confidence 0.92 under dictionary v2).",
    id = "tempest:report:pilot",
    media_type = "text/plain",
    dependencies = list(claim_v2, evidence_v2, v2_root)
  )
  decision_v2 <- graft::graft_accept(
    store,
    x = report_v2,
    stream = "tempest:pilot",
    expected = scenario$decisions$tempest_v1,
    key = "tempest-pilot-v2",
    actor = "reviewer:alice",
    reason = "Reviewed correction adopting dictionary v2 without altering v1 history.",
    purpose = "research-evidence"
  )
  list(
    decision = decision_v2,
    report_ref = report_v2,
    claim_ref = claim_v2,
    evidence_ref = evidence_v2,
    source_rev_ref = source_rev
  )
}
