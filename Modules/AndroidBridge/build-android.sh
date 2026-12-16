#!/usr/bin/env bash
# Builds CisumBridge.aar (libCisumBridge.so, static Swift stdlib, plus libc++_shared.so) with swan's
# `swift android aar` and puts it in the app, with YouTube's EJS solver scripts.
# Usage: ./build-android.sh [path/to/cisum-android]   (default: ~/Programming/Kotlin/cisum)
# Needs: swiftly toolchain 6.4.2, the swift-6.4.2-RELEASE_android Swift SDK with NDK r30 linked via
# its scripts/setup-android-sdk.sh, and swan (github.com/atpugvaraa/swan: `swift run swift-android install`).
# See ANDROID.md.
set -euo pipefail
cd "$(dirname "$0")"

APP=${1:-$HOME/Programming/Kotlin/cisum}

AAR=$(swift android aar CisumBridge -c release --static-swift-stdlib | tail -1)
mkdir -p "$APP/app/libs"
cp "$AAR" "$APP/app/libs/CisumBridge.aar"

# YouTube's EJS challenge solver, preloaded into SwiftJS's WebView (no JavaScriptCore on Android).
ASSETS="$APP/app/src/main/assets"
mkdir -p "$ASSETS"
cp ../../Packages/StreamingKit/YouTubeSDK/Sources/YouTubeSDK/Resources/yt.solver.*.min.js "$ASSETS/"
unzip -l "$APP/app/libs/CisumBridge.aar"
