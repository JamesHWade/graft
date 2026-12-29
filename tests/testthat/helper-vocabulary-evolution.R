evolution_fixture_dir <- function() {
  path <- system.file(
    "examples",
    "vocabulary-evolution",
    package = "graft"
  )
  if (!nzchar(path)) {
    path <- test_path("..", "..", "inst", "examples", "vocabulary-evolution")
  }
  path
}

evolution_load_helpers <- function() {
  path <- file.path(evolution_fixture_dir(), "evolution.R")
  env <- new.env(parent = baseenv())
  sys.source(path, envir = env)
  env
}

evolution_copy_release_dir <- function(version, envir = parent.frame()) {
  src <- file.path(evolution_fixture_dir(), version)
  dest <- withr::local_tempdir(.local_envir = envir)
  file.copy(list.files(src, full.names = TRUE), dest)
  dest
}
