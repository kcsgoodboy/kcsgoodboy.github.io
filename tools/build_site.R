library(babelquarto)

run_step <- function(command, args) {
  status <- system2(command, args)
  if (status != 0L) stop("Failed to run ", command, " ", paste(args, collapse = " "))
}

build_pages <- function() {
  # Keep staging on the same filesystem so directory renames work.
  staging <- tempfile(".pages-build-", tmpdir = ".")
  previous <- tempfile(".pages-previous-", tmpdir = ".")
  on.exit(unlink(staging, recursive = TRUE), add = TRUE)

  run_step("node", c("tools/pages/optimize.mjs", staging))
  run_step("python3", c("tools/pages/verify.py", staging))
  if (!file.exists(file.path(staging, ".nojekyll"))) {
    stopifnot(file.create(file.path(staging, ".nojekyll")))
  }

  if (dir.exists("_pages") && !file.rename("_pages", previous)) {
    stop("Could not move the previous _pages build")
  }
  if (!file.rename(staging, "_pages")) {
    if (dir.exists(previous) && !file.rename(previous, "_pages")) {
      stop("Restore the previous build from ", previous)
    }
    stop("Could not install the verified _pages build")
  }
  if (dir.exists(previous)) unlink(previous, recursive = TRUE)
  message("Verified site ready in _pages/")
}

source("tools/incremental.R")

main <- function(args) {
  forced <- character()
  if (identical(args, "--help")) {
    cat("Usage: Rscript tools/build_site.R [--full | --file path/to/file.qmd]\n")
    return(invisible(NULL))
  }
  if (length(args) == 2L && args[1] == "--file") {
    forced <- as.character(fs::path_rel(normalizePath(args[2], mustWork = TRUE)))
    if (!endsWith(forced, ".qmd") || !forced %in% source_files()) stop("Not a project QMD: ", forced)
  } else if (length(args) && !identical(args, "--full")) {
    stop("Expected --full or --file path/to/file.qmd")
  }

  if (!file.exists("tools/pages/node_modules/sharp/package.json")) {
    run_step("npm", c("ci", "--prefix", "tools/pages"))
  }
  run_step("python3", "tools/generate_recent_activities.py")
  fs::dir_create(".build-cache")
  state <- ".build-cache/build.rds"
  now <- snapshot()
  old <- if (file.exists(state)) tryCatch(readRDS(state), error = function(e) NULL)
  plan <- if (!identical(args, "--full")) plan_build(old, now, forced)
  if (!is.null(plan) && !length(plan$docs) && !length(plan$resources)) {
    if (file.exists("_pages/.nojekyll") && identical(old$distribution, distribution())) {
      message("No changes since the last verified build.")
      return(invisible(NULL))
    }
    message("No render changes. Refreshing verified distribution from image cache.")
    build_pages()
    old$distribution <- distribution()
    saveRDS(old, state)
    return(invisible(NULL))
  }
  # Quarto skips project inputs if the workspace path contains a dot-directory.
  work <- tempfile("site-render-", tmpdir = getwd())
  dir.create(work)
  on.exit(unlink(work, recursive = TRUE), add = TRUE)
  site <- file.path(work, "site")
  if (!is.null(plan)) {
    message("Incremental build: ", length(plan$docs), " QMD, ", length(plan$resources), " assets")
    tryCatch(render_changes(work, site, plan), error = function(e) {
      message("Incremental render failed: ", conditionMessage(e), ". Retrying full build.")
      plan <<- NULL
    })
  }
  if (is.null(plan)) {
    message("Full bilingual render")
    project <- file.path(work, "project")
    copy_sources(project)
    babelquarto::render_website(project_path = project, preview = FALSE)
    site <- file.path(project, "_site")
  }

  # Standalone demos use ?lang= rather than BabelQuarto's alternate URLs.
  for (output in c(site, file.path(site, "ko"))) {
    if (!file.copy("contents/files/examples", file.path(output, "contents/files"),
                   recursive = TRUE, overwrite = TRUE)) stop("Could not copy examples")
  }
  previous <- file.path(work, "previous")
  if (dir.exists("_site")) fs::file_move("_site", previous)
  tryCatch({
    fs::file_move(site, "_site")
    build_pages()
  }, error = function(e) {
    if (dir.exists("_site")) fs::file_move("_site", file.path(work, "failed"))
    if (dir.exists(previous)) fs::file_move(previous, "_site")
    stop(e)
  })
  now$outputs <- outputs()
  now$distribution <- distribution()
  saveRDS(now, state)
}

main(commandArgs(trailingOnly = TRUE))
