#!/usr/bin/env bash
# Fetches the pinned llama.cpp XCFramework into Vendor/ (needed to build; not in git).
# The language model itself is not part of the build: it lives in
# ~/Library/Application Support/Orgize/Models and Orgize never downloads it.
set -euo pipefail
TAG=b13394
SHA=b9e8cd8ee1b30eeb571d98eee4150153511728a23ff3aced012233bbf1b6f753
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT/Vendor/dl"
ZIP="$ROOT/Vendor/dl/llama-$TAG-xcframework.zip"
[[ -f "$ZIP" ]] || curl -fsSL -o "$ZIP" "https://github.com/ggml-org/llama.cpp/releases/download/$TAG/llama-$TAG-xcframework.zip"
echo "$SHA  $ZIP" | shasum -a 256 -c -
unzip -q -o "$ZIP" -d "$ROOT/Vendor"
echo "✓ llama.cpp $TAG in Vendor/build-apple/llama.xcframework"
