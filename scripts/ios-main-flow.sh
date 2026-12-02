#!/usr/bin/env bash
# The iOS main flow (TryItTests) on one simulator: Try it opens the demo, an approval answered, a message sent and
# replied to, Settings and its diagnostics, leaving the demo; a bad pasted code read out in words from TailPocket's
# native bridge; local diagnostics kept across a restart and shared only when asked. The simulator is booted, the app
# uninstalled (the flow starts from the welcome screen), the test run, and the simulator shut down again.
#   scripts/ios-main-flow.sh <udid> [shots-dir]
# Needs NSH_HOME (scripts/ios-bundle.sh). Nightly runs it on the public CI's macOS runner after scripts/ios-shots.sh;
# locally, check that no other simulator or emulator is running first.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UDID="${1:?iPhone udid}" SHOTS="${2:-}"
DERIVED="$ROOT/ios/build/derived"
BUNDLE=io.jingtao.boop

"$ROOT/scripts/ios-bundle.sh" >/dev/null
xcodebuild -project "$ROOT/ios/DeepSeekBot.xcodeproj" -scheme DeepSeekBot -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  build-for-testing | tail -2
RUN="$(ls "$DERIVED"/Build/Products/*.xctestrun | head -1)"

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl uninstall "$UDID" "$BUNDLE" || true
result="$ROOT/ios/build/main-flow.xcresult"; rm -rf "$result"
if [ -n "$SHOTS" ]; then mkdir -p "$SHOTS"; export TEST_RUNNER_SHOTS="$SHOTS"; fi
rc=0
xcodebuild test-without-building -xctestrun "$RUN" -destination "id=$UDID" \
  -only-testing:DeepSeekBotUITests/TryItTests -collect-test-diagnostics never -resultBundlePath "$result" \
  > "$ROOT/ios/build/main-flow.log" 2>&1 || rc=$?
grep -E "error:|Test Case .* (passed|failed)" "$ROOT/ios/build/main-flow.log" || true
xcrun simctl shutdown "$UDID" || true
exit $rc
