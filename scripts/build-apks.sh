#!/usr/bin/env bash
# Builds the release APKs into dist/ as Core360-<version>-{full,lite}-{universal,arm64-v8a,armeabi-v7a}.apk
# (version from mobile/pubspec.yaml). Signed with the debug key until mobile/android/key.properties exists.
# Usage (Git Bash, from anywhere):  bash scripts/build-apks.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLUTTER="/d/Saikishor/tools/flutter/bin/flutter"
export JAVA_HOME="/c/Program Files/Android/Android Studio/jbr"
export JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true

cd "$ROOT/mobile"
VERSION="$(grep -m1 '^version:' pubspec.yaml | sed -E 's/version:[[:space:]]*([^+]+).*/\1/')"
OUT="build/app/outputs/flutter-apk"
mkdir -p "$ROOT/dist"

for flavor in full lite; do
  "$FLUTTER" build apk --release --flavor "$flavor"
  cp "$OUT/app-$flavor-release.apk" "$ROOT/dist/Core360-$VERSION-$flavor-universal.apk"

  "$FLUTTER" build apk --release --flavor "$flavor" --split-per-abi
  for abi in arm64-v8a armeabi-v7a; do
    cp "$OUT/app-$abi-$flavor-release.apk" "$ROOT/dist/Core360-$VERSION-$flavor-$abi.apk"
  done
done

ls -la "$ROOT/dist" | grep "Core360-$VERSION"
