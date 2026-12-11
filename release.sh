#!/usr/bin/env bash
set -e

get_prop() {
  grep "^$1=" local.properties 2>/dev/null | cut -d'=' -f2- | tr -d '\r\n'
}

KEYSTORE_PATH="$(get_prop RELEASE_STORE_FILE)"
KEYSTORE_PATH="${KEYSTORE_PATH:-$HOME/android-keystore/release-key.jks}"
KEY_ALIAS="$(get_prop RELEASE_KEY_ALIAS)"
KEY_ALIAS="${KEY_ALIAS:-skyway}"
KEYSTORE_PASSWORD="$(get_prop RELEASE_STORE_PASSWORD)"
KEY_PASSWORD="$(get_prop RELEASE_KEY_PASSWORD)"

./gradlew assembleRelease
BUILD_TOOLS="$(find "$PWD/buildscripts/sdk/build-tools" /opt/android-sdk/build-tools "${ANDROID_HOME:-/nonexistent}/build-tools" -maxdepth 1 -mindepth 1 2>/dev/null | sort -V | tail -n 1)"
UNSIGNED_APK="$(find app/build/outputs/apk -name '*release*.apk' | head -n 1)"

"$BUILD_TOOLS/zipalign" -f -p 4 "$UNSIGNED_APK" mpv-release-aligned.apk

if [ -n "$KEYSTORE_PASSWORD" ] && [ -n "$KEY_PASSWORD" ]; then
  "$BUILD_TOOLS/apksigner" sign \
    --ks "$KEYSTORE_PATH" \
    --ks-key-alias "$KEY_ALIAS" \
    --ks-pass "pass:$KEYSTORE_PASSWORD" \
    --key-pass "pass:$KEY_PASSWORD" \
    --v4-signing-enabled false --v4-signing-enabled false --out mpv-arm64-release-signed.apk \
    mpv-release-aligned.apk
else
  "$BUILD_TOOLS/apksigner" sign \
    --ks "$KEYSTORE_PATH" \
    --ks-key-alias "$KEY_ALIAS" \
    --v4-signing-enabled false --v4-signing-enabled false --out mpv-arm64-release-signed.apk \
    mpv-release-aligned.apk
fi

rm -f mpv-release-aligned.apk
echo "Selesai: mpv-arm64-release-signed.apk berhasil ditandatangani dengan $KEY_ALIAS"
