#!/usr/bin/env bash
# Builds libCisumBridge.so for Android and puts it, with libc++_shared.so, into the app's
# CisumBridge.aar (replacing the .so entries in place).
# Usage: ./build-android.sh [path/to/cisum-android]   (default: ~/Programming/Kotlin/cisum)
# Needs: swiftly toolchain 6.4.2, `swift sdk install` of swift-6.4.2-RELEASE_android, NDK r30
# linked via the SDK's scripts/setup-android-sdk.sh. See ANDROID.md.
set -euo pipefail
cd "$(dirname "$0")"

SDK=swift-6.4.2-RELEASE_android
TRIPLE=aarch64-unknown-linux-android28
APP=${1:-$HOME/Programming/Kotlin/cisum}
AAR="$APP/app/libs/CisumBridge.aar"
NDK=${ANDROID_NDK_HOME:-$HOME/Library/Android/sdk/ndk/30.0.16248370}
LLVM=$(echo "$NDK"/toolchains/llvm/prebuilt/*)

swift build -c release --product CisumBridge --swift-sdk "$SDK" --triple "$TRIPLE" --static-swift-stdlib

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/jni/arm64-v8a"
if [ ! -f "$AAR" ]; then # fresh checkout or CI: make the AAR's shell (no Java code, just the .so files)
  mkdir -p "$(dirname "$AAR")"
  printf '<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="swift.cisumbridge">\n    <uses-sdk android:minSdkVersion="28" />\n</manifest>\n' > "$STAGE/AndroidManifest.xml"
  printf 'PK\005\006\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0' > "$STAGE/classes.jar" # empty zip
  : > "$STAGE/R.txt"
  (cd "$STAGE" && zip -q "$AAR" AndroidManifest.xml classes.jar R.txt)
fi
"$LLVM/bin/llvm-strip" -o "$STAGE/jni/arm64-v8a/libCisumBridge.so" ".build/out/Products/Release-android-aarch64/libCisumBridge.so"
cp "$LLVM/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" "$STAGE/jni/arm64-v8a/"
(cd "$STAGE" && zip -q "$AAR" jni/arm64-v8a/*)

# YouTube's EJS challenge solver, preloaded into SwiftJS's WebView (no JavaScriptCore on Android).
ASSETS="$APP/app/src/main/assets"
mkdir -p "$ASSETS"
cp ../../Packages/StreamingKit/YouTubeSDK/Sources/YouTubeSDK/Resources/yt.solver.*.min.js "$ASSETS/"
unzip -l "$AAR" | grep jni/
