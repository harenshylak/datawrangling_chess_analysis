# Project-local package caches keep the course runtime separate from Anaconda.
# Run from the project root, before the unchanged course setup chunks.
runtime_root <- file.path(getwd(), ".runtime")
runtime_paths <- file.path(runtime_root,
                          c("r-library", "uv-cache", "uv/python", "uv-tools"))
for (path in runtime_paths) {
  dir.create(path, recursive = TRUE, showWarnings = FALSE)
}
.libPaths(c(runtime_paths[1], .libPaths()))

Sys.setenv(
  R_LIBS_USER = runtime_paths[1],
  RETICULATE_PYTHON = "managed",
  RETICULATE_USE_MANAGED_VENV = "yes",
  UV_CACHE_DIR = runtime_paths[2],
  UV_PYTHON_INSTALL_DIR = runtime_paths[3],
  UV_TOOL_DIR = runtime_paths[4],
  UV_NATIVE_TLS = "true"
)

# RStudio on this Mac may start with a PATH that omits Homebrew.
if (!nzchar(Sys.which("uv")) && file.exists("/opt/homebrew/bin/uv")) {
  Sys.setenv(RETICULATE_UV = "/opt/homebrew/bin/uv")
}
