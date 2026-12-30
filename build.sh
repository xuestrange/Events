#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# SwiftPM and the icon generator must use the same Xcode SDK.
SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export SDKROOT
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
mkdir -p "$CLANG_MODULE_CACHE_PATH"

flags=(--sdk "$SDKROOT" --cache-path "$PWD/.build/cache" --manifest-cache local
       --config-path "$PWD/.build/config" --security-path "$PWD/.build/security")
if [[ "${1:-}" == "test" ]]; then
    exec xcrun --sdk macosx swift test "${flags[@]}"
fi
build=(xcrun --sdk macosx swift build --configuration release "${flags[@]}")

plutil -lint Resources/Info.plist Resources/Events.entitlements
"${build[@]}" --product Events
bin="$("${build[@]}" --show-bin-path)"
if [[ ! -s Resources/AppIcon.icns || Tools/DrawIcon.swift -nt Resources/AppIcon.icns ]]; then
    xcrun --sdk macosx swift Tools/DrawIcon.swift
fi

app="${EVENTS_DIST_DIR:-$PWD/dist}/Events.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/Events" "$app/Contents/MacOS/Events"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
install -m 644 Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

for language in en zh-Hans; do
    directory="$app/Contents/Resources/$language.lproj"
    mkdir -p "$directory"
    plutil -lint "Resources/$language.lproj/InfoPlist.strings"
    install -m 644 "Resources/$language.lproj/InfoPlist.strings" "$directory/"
done

# A local ad hoc signature requires no developer account or signing identity.
codesign --force --sign - --timestamp=none --entitlements Resources/Events.entitlements "$app"
codesign --verify --strict --verbose=2 "$app"
entitlements="$(codesign --display --entitlements - --xml "$app")"
for key in app-sandbox 'personal-information\.calendars'; do
    if [[ "$(plutil -extract "com\.apple\.security\.$key" raw - <<< "$entitlements")" != true ]]; then
        printf 'Missing entitlement: %s\n' "$key" >&2
        exit 1
    fi
done
printf 'Built %s\n' "$app"
