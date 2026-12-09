#!/bin/bash
# Rebuild github-contrib from fetcher/ and put the binary at the repo root,
# where BarWidget.qml runs it. Commit the binary: `omarchy plugin add` only
# clones the repo, it doesn't build anything.
# Builds outside the repo so the shell doesn't reload the plugin on every
# file cargo writes when the repo is also the installed plugin.
set -euo pipefail
cd "$(dirname "$0")"
target="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-github-widget"
cargo build --release --locked --manifest-path fetcher/Cargo.toml --target-dir "$target"
install -m 755 "$target/release/github-contrib" github-contrib
ls -l github-contrib
