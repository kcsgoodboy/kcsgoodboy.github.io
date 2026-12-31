# Keep the build workspace small. In particular, BabelQuarto copies the project
# for each language, so never pass it .venv, previous deployments or local caches.
source_dirs <- c("posts", "projects", "contents", "assets", "_extensions", "_freeze")
source_files <- function() {
  paths <- c(list.files(pattern = "\\.(qmd|ipynb|yml|html|bib)$"), ".nojekyll", "robots.txt",
             "tools/generate_recent_activities.py",
             unlist(lapply(source_dirs, list.files, recursive = TRUE, full.names = TRUE)))
  sort(paths[!grepl("^(contents/generated/)|\\.quarto_ipynb$", paths)])
}

snapshot <- function() {
  inputs <- source_files()
  files <- tools::md5sum(c(inputs, "tools/build_site.R", "tools/incremental.R"))
  docs <- inputs[endsWith(inputs, ".qmd")]
  headers <- vapply(docs, function(p) {
    lines <- readLines(p, warn = FALSE)
    split <- which(trimws(lines) == "---")
    if (length(split) < 2 || split[1] != 1) return("")
    paste(lines[seq_len(split[2])], collapse = "\n")
  }, character(1))
  list(files = files, headers = headers, day = Sys.Date(),
       versions = c(as.character(packageVersion("babelquarto")),
                    system2("quarto", "--version", stdout = TRUE),
                    Sys.getenv(c("QUARTO_PROFILE", "BABELQUARTO_CI_URL"))))
}

# Detect replaced/removed outputs (e.g. a branch switch or manual render).
outputs <- function(dir = "_site") {
  paths <- list.files(dir, recursive = TRUE, full.names = TRUE)
  tools::md5sum(paths)
}

distribution <- function() {
  c(outputs("_pages"), tools::md5sum(c("tools/pages/optimize.mjs", "tools/pages/verify.py",
                                      "tools/pages/package-lock.json")))
}

plan_build <- function(old, now, forced) {
  if (is.null(old) || !identical(old$versions, now$versions) ||
      !identical(old$outputs, outputs())) return(NULL)
  if (length(setdiff(names(old$files), names(now$files)))) return(NULL)
  added <- setdiff(names(now$files), names(old$files))
  common <- intersect(names(now$files), names(old$files))
  changed <- unique(c(forced, added, common[now$files[common] != old$files[common]]))
  docs <- changed[endsWith(changed, ".qmd")]
  if (!identical(old$day, now$day)) {
    docs <- union(docs, names(now$headers)[grepl("(?m)^date: +today *$", now$headers, perl = TRUE)])
  }
  resources <- setdiff(changed, docs)
  # Only direct copies can bypass Quarto. Unknown dependencies require a full build.
  direct <- grepl("^contents/(files/|images/activities/)|^assets/js/torque-demo\\.js$", resources)
  images <- grepl("^(posts|projects|contents/images)/.*\\.(png|jpe?g|webp|gif|svg|mp4)$",
                  resources, ignore.case = TRUE)
  if (any(!(direct | images))) return(NULL)
  for (p in resources[images & !direct]) {
    if (!any(file.exists(file.path(c("_site", "_site/ko"), p))) && !length(docs)) return(NULL)
  }
  for (p in docs) {
    suffix <- if (endsWith(p, ".ko.qmd")) ".ko.qmd" else ".qmd"
    if (p %in% added) {
      # Adding a translation also enables the switch on its existing counterpart.
      other <- if (suffix == ".qmd") sub("\\.qmd$", ".ko.qmd", p) else sub("\\.ko.qmd$", ".qmd", p)
      if (file.exists(other)) docs <- c(docs, other)
    }
    if (startsWith(p, "posts/")) {
      # The blog also displays reading time, which depends on body edits.
      docs <- c(docs, paste0("blog", suffix))
      if (!identical(old$headers[p], now$headers[p])) docs <- c(docs, paste0("index", suffix))
    }
    if (p == paste0("activities", suffix)) docs <- c(docs, paste0("index", suffix))
  }
  list(docs = unique(docs), resources = resources, direct = resources[direct])
}

copy_sources <- function(dest) {
  dir.create(dest, recursive = TRUE)
  paths <- source_files()
  # The Quarto freeze key for the home page can miss changed activity includes.
  paths <- paths[!grepl("^_freeze/index(\\.ko)?/", paths)]
  dirs <- unique(dirname(paths))
  fs::dir_create(file.path(dest, dirs))
  fs::file_copy(paths, file.path(dest, paths))
  fs::dir_create(file.path(dest, "contents/generated"))
  generated <- list.files("contents/generated", full.names = TRUE)
  fs::file_copy(generated, file.path(dest, generated))
}

# Use the same language profiles and filenames as BabelQuarto. Seed Quarto's
# native incremental search/listing indexes with the existing language outputs.
render_language <- function(work, site, lang, docs, config, url) {
  copy_sources(work)
  ko <- lang == "ko"
  qmd <- list.files(work, pattern = "\\.qmd$", recursive = TRUE, full.names = TRUE)
  translated <- endsWith(qmd, ".ko.qmd")
  fs::file_delete(qmd[translated != ko])
  if (ko) {
    fs::file_move(qmd[translated], sub("\\.ko.qmd$", ".qmd", qmd[translated]))
    config$lang <- "ko"
    config$website[["site-url"]] <- paste0(url, "/ko")
    for (key in c("title", "subtitle", "description")) {
      localized <- config[[paste0(key, "-ko")]]
      if (!is.null(localized)) config$website[[key]] <- localized
    }
    yaml::write_yaml(babelquarto:::replace_true_false(config), file.path(work, "_quarto.yml"))
  }
  dest <- if (ko) file.path(site, "ko") else site
  temp_site <- file.path(work, "_site")
  fs::file_move(dest, temp_site)
  if (ko) fs::file_move(file.path(site, "sitemap.xml"), file.path(temp_site, "sitemap.xml"))
  targets <- sub("\\.ko.qmd$", ".qmd", docs)
  # Render listing pages last so they read updated post HTML.
  targets <- c(setdiff(targets, c("blog.qmd", "index.qmd")), intersect(targets, c("blog.qmd", "index.qmd")))
  withr::with_dir(work, {
    for (target in targets) {
      message("[", lang, "] ", target)
      quarto::quarto_render(input = target, profile = lang, as_job = FALSE,
        quiet = TRUE, metadata = if (ko) list("lang-ko" = "yes") else list("lang-en" = "true"))
      if (file.exists(sub("\\.qmd$", ".html", target))) stop("Rendered outside the project")
    }
  })
  fs::file_move(temp_site, dest)
  if (ko) fs::file_move(file.path(dest, "sitemap.xml"), file.path(site, "sitemap.xml"))
}

render_changes <- function(work, site, plan) {
  fs::dir_copy("_site", site)
  config <- babelquarto:::read_yaml("_quarto.yml")
  url <- babelquarto:::site_url(config, "website")
  for (p in plan$resources) {
    for (base in c(site, file.path(site, "ko"))) {
      dest <- file.path(base, p)
      if (p %in% plan$direct || file.exists(dest)) {
        fs::dir_create(dirname(dest))
        fs::file_copy(p, dest, overwrite = TRUE)
      }
    }
  }
  languages <- ifelse(endsWith(plan$docs, ".ko.qmd"), "ko", "en")
  for (lang in unique(languages)) {
    render_language(file.path(work, lang), site, lang, plan$docs[languages == lang], config, url)
  }
  # Both outputs must exist before we attach cross-language navigation.
  for (i in seq_along(plan$docs)) {
    lang <- languages[i]
    page <- file.path(if (lang == "ko") file.path(site, "ko") else site,
                      sub("(\\.ko)?\\.qmd$", ".html", plan$docs[i]))
    stopifnot(file.exists(page))
    if (any(grepl("id=\"languages-links-parent\"", readLines(page, warn = FALSE), fixed = TRUE))) {
      stop("Quarto did not refresh ", page)
    }
    babelquarto:::add_links(page, "en", if (lang == "ko") "en" else "ko",
                            url, "website", config, site, lang, getwd())
    babelquarto:::add_cross_links(page, lang, "en", config, url, site)
  }
}
