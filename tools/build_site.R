library(babelquarto)

status <- system2("python3", "tools/generate_recent_activities.py")
if (status != 0L) {
  stop("Failed to generate recent activities.")
}

babelquarto::render_website()