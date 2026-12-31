# Run from the repository root. Only the isolated fixture below is modified.
source("tools/incremental.R")
fixture <- tempfile("plan-")
dir.create(fixture)
withr::with_dir(fixture, {
  dir.create("_site")
  dir.create("posts")
  dir.create("contents")
  dir.create("contents/files")
  p <- "posts/post.ko.qmd"
  file.create(p, "posts/post.qmd", "index.qmd", "header.html", "contents/files/demo.html")
  state <- function() {
    files <- list.files(recursive = TRUE)
    list(files = tools::md5sum(files), headers = setNames("old", p),
         outputs = outputs(), day = Sys.Date())
  }
  old <- state()
  plan <- function() plan_build(old, state(), character())
  stopifnot(!length(plan()$docs), is.null(plan_build(NULL, old, character())))
  stopifnot(identical(plan_build(old, old, "index.qmd")$docs, "index.qmd"))

  writeLines("changed", p)
  stopifnot(setequal(plan()$docs, c(p, "blog.ko.qmd")))
  now <- state()
  now$headers[p] <- "new"
  stopifnot(setequal(plan_build(old, now, character())$docs, c(p, "blog.ko.qmd", "index.ko.qmd")))
  old <- now
  old$files <- old$files[names(old$files) != p]
  stopifnot(all(c(p, "posts/post.qmd", "index.ko.qmd") %in% plan()$docs))

  old <- state()
  writeLines("new", "contents/files/demo.html")
  stopifnot(!length(plan()$docs), identical(plan()$resources, "contents/files/demo.html"))
  old <- state()
  file.create("activities.qmd")
  stopifnot(setequal(plan()$docs, c("activities.qmd", "index.qmd")))
  old <- state()
  writeLines("shared", "header.html")
  stopifnot(is.null(plan()))
  old <- state()
  file.remove(p)
  stopifnot(is.null(plan()))
})
unlink(fixture, recursive = TRUE)
message("Incremental plan checks passed")
