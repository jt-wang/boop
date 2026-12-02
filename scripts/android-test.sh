#!/usr/bin/env bash
# The Android shell's tests: JVM unit tests, then the instrumented ones on a device or emulator.
#   scripts/android-test.sh [serial]     (default: the only device adb sees; ANDROID_SERIAL works too)
# Uninstalls io.jingtao.boop from that device first, with its data, then installs the debug build and its test APK.
# ModuleOpenTest needs signed packages: the tip calculator in android/app/src/androidTest/module, signed once with
# a release key certified by root A (the bot's) and once by root B (another bot's), as src/ui.ts signs modules.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

[ $# -gt 0 ] && export ANDROID_SERIAL="$1"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
. "$ROOT/scripts/nsh-require.sh"

"$ROOT/scripts/android-build.sh" --debug

OUT="$ROOT/android/app/build/generated/uiFixtures"
KEYS="$(mktemp -d)"
trap 'rm -rf "$KEYS"' EXIT
rm -rf "$OUT"; mkdir -p "$OUT/ui"
for who in a b; do
  "$NSH_BIN" keygen "$KEYS/root-$who" >/dev/null
  "$NSH_BIN" keygen "$KEYS/release-$who" >/dev/null
  "$NSH_BIN" certify --root "$KEYS/root-$who.secret" --key "$KEYS/release-$who.pub" --apps 'dev.deepseekbot.ui.*' --days 1 -o "$KEYS/release-$who.cert" >/dev/null
done
MOD="$ROOT/android/app/src/androidTest/module"
"$NSH_BIN" publish "$MOD" --key "$KEYS/release-a.secret" --cert "$KEYS/release-a.cert" -o "$OUT/ui/signed.nshpkg" --source-map none >/dev/null
"$NSH_BIN" publish "$MOD" --key "$KEYS/release-b.secret" --cert "$KEYS/release-b.cert" -o "$OUT/ui/foreign.nshpkg" --source-map none >/dev/null
cp "$KEYS/root-a.pub" "$OUT/ui/root.pub"
rm -rf "$MOD/.nsh"
ls -l "$OUT/ui"

cd "$ROOT/android"
# what the test runs below compile against, resolved first with scripts/gradle-retry.sh's one retry for a failed
# lookup; the test runs themselves are not retried, so a failing test fails once
"$ROOT/scripts/gradle-retry.sh" "$ROOT/android" --quiet assembleDebugAndroidTest compileDebugUnitTestSources
./gradlew --quiet testDebugUnitTest
# PushNotificationTest revokes the notification permission. If an earlier install already holds it, Android kills the
# app for the revoke, and the tests run inside that process (measured 2026-11-05: "Killing … permissions revoked").
# Gradle uninstalls the app after the run anyway, so nothing more is lost by doing it first.
"$ANDROID_HOME/platform-tools/adb" uninstall io.jingtao.boop >/dev/null 2>&1 || true
# The device's Wi-Fi with one IPv4 address. Right after a cold boot the API 35 emulator's wlan0 holds two, its usual
# one and a secondary one, and keeps both (measured 2026-11-27). NetworkRecoveryTest pairs at the Wi-Fi address and
# its first Wi-Fi toggle drops the secondary one, so a pairing made at it never comes back. One toggle clears it.
wlan_addresses() { "$ANDROID_HOME/platform-tools/adb" shell ip -4 -o addr show wlan0 2>/dev/null | grep -c ' inet ' || true; }
if [ "$(wlan_addresses)" -gt 1 ]; then
  echo "wlan0 holds $(wlan_addresses) IPv4 addresses; Wi-Fi off and on once"
  "$ANDROID_HOME/platform-tools/adb" shell svc wifi disable; sleep 3; "$ANDROID_HOME/platform-tools/adb" shell svc wifi enable
  for _ in $(seq 1 30); do [ "$(wlan_addresses)" = 1 ] && break; sleep 2; done
  [ "$(wlan_addresses)" = 1 ] || { echo "wlan0 holds $(wlan_addresses) IPv4 addresses after a Wi-Fi toggle, not one" >&2; exit 1; }
fi
./gradlew --quiet connectedDebugAndroidTest
echo "results: android/app/build/reports/androidTests/connected/debug/index.html"
