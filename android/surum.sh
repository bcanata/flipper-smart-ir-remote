#!/usr/bin/env bash
# Imzali surum paketleri: GitHub icin APK, Play icin AAB (android/dist/).
# Parola terminalde sorulur; diske, Gradle'a ya da loga yazilmaz.
#
#   SMARTIR_KEYSTORE=/depo/disinda/smartir.jks android/surum.sh
set -euo pipefail
cd "$(dirname "$0")"
: "${SMARTIR_KEYSTORE:?anahtar dosyasinin yolunu ver}"
: "${ANDROID_HOME:?Android SDK yolunu ver}"
ALIAS=${SMARTIR_KEY_ALIAS:-smartir}
[ -f "$SMARTIR_KEYSTORE" ] || { echo "Anahtar dosyasi yok" >&2; exit 1; }
BT=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
V=$(sed -n 's/.*versionName = "\(.*\)".*/\1/p' app/build.gradle.kts)

./gradlew testDebugUnitTest lintRelease assembleRelease bundleRelease --console=plain -q

read -rsp "Anahtar parolasi: " SMARTIR_PW; echo
export SMARTIR_PW
trap 'unset SMARTIR_PW' EXIT

rm -rf dist && mkdir dist
APK=dist/smart_ir_remote-android-v$V.apk
AAB=dist/smart_ir_remote-android-v$V.aab
"$BT/apksigner" sign --ks "$SMARTIR_KEYSTORE" --ks-key-alias "$ALIAS" --ks-pass env:SMARTIR_PW \
    --out "$APK" app/build/outputs/apk/release/app-release-unsigned.apk
rm -f "$APK.idsig"
cp app/build/outputs/bundle/release/app-release.aab "$AAB"
jarsigner -keystore "$SMARTIR_KEYSTORE" -storepass:env SMARTIR_PW -sigalg SHA256withRSA -digestalg SHA-256 \
    "$AAB" "$ALIAS" >/dev/null

"$BT/apksigner" verify --print-certs "$APK" | grep -E "certificate (DN|SHA-256)"
jarsigner -verify "$AAB" | grep -m1 -i "verified"
(cd dist && shasum -a 256 ./* | tee SHA256SUMS.txt)
cat <<M

GitHub taslagi (yayimlanmaz; --latest=false: "latest" Flipper uygulamasinda kalir):
  gh release create android-v$V android/$APK android/dist/SHA256SUMS.txt --draft --latest=false \\
    --title "Android v$V" --notes-file android/play/surum-notu.md
Yayimlarken (web yerine): gh release edit android-v$V --draft=false --latest=false
M
