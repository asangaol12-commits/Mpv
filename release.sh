#!/usr/bin/env bash
set -e

KEYSTORE_PATH="${KEYSTORE_PATH:-$HOME/android-keystore/release-key.jks}"
KEY_ALIAS="${KEY_ALIAS:-skyway}"

./gradlew assembleRelease
BUILD_TOOLS="$(find "$PWD/buildscripts/sdk/build-tools" /opt/android-sdk/build-tools "${ANDROID_HOME:-/nonexistent}/build-tools" -maxdepth 1 -mindepth 1 2>/dev/null | sort -V | tail -n 1)"
UNSIGNED_APK="$(find app/build/outputs/apk -name '*release*.apk' | head -n 1)"

"$BUILD_TOOLS/zipalign" -f -p 4 "$UNSIGNED_APK" mpv-release-aligned.apk
"$BUILD_TOOLS/apksigner" sign \
  --ks "$KEYSTORE_PATH" \
  --ks-key-alias "$KEY_ALIAS" \
  --out mpv-arm64-release-signed.apk \
  mpv-release-aligned.apk
rm -f mpv-release-aligned.apk
echo "Selesai: mpv-arm64-release-signed.apk berhasil ditandatangani dengan $KEY_ALIAS"
