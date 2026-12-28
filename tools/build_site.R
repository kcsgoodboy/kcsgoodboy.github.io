library(babelquarto)

status <- system2("python3", "tools/generate_recent_activities.py")
if (status != 0L) {
  stop("Failed to generate recent activities.")
}

babelquarto::render_website()

# Standalone demos switch languages via ?lang=, so keep BabelQuarto from
# pointing them at nonexistent .ko.html translations.
examples <- "contents/files/examples"
for (output in c("_site", "_site/ko")) {
  file.copy(examples, file.path(output, "contents/files"),
            recursive = TRUE, overwrite = TRUE) || stop("Could not copy examples")
}
