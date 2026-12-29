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

if (!file.exists("tools/pages/node_modules/sharp/package.json")) {
  run_step("npm", c("ci", "--prefix", "tools/pages"))
}
run_step("python3", "tools/generate_recent_activities.py")
babelquarto::render_website(preview = FALSE)

# Standalone demos switch languages via ?lang=, so keep BabelQuarto from
# pointing them at nonexistent .ko.html translations.
examples <- "contents/files/examples"
for (output in c("_site", "_site/ko")) {
  file.copy(examples, file.path(output, "contents/files"),
            recursive = TRUE, overwrite = TRUE) || stop("Could not copy examples")
}

build_pages()
