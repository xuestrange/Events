#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
sources=()
for file in Sources/Events/*.swift; do
    if [[ "$file" != */EventsApp.swift ]]; then sources+=("$file"); fi
done
xcrun --sdk macosx swiftc -swift-version 6 -parse-as-library \
    -target "$(uname -m)-apple-macos27.0" "${sources[@]}" Tools/CheckPopover.swift -o .build/CheckPopover
.build/CheckPopover
