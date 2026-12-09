#!/bin/bash
# Build the fetcher and install the plugin into Omarchy's plugin folder.
set -euo pipefail
cd "$(dirname "$0")"
dest="$HOME/.config/omarchy/plugins/alexey.github"
cargo build --release
mkdir -p "$dest"
cp -r plugin/. "$dest/"
install -m 755 target/release/github-contrib "$dest/github-contrib"
echo "Installed to $dest. Run omarchy-restart-shell if the bar doesn't pick it up."
