#!/bin/bash
# CTest tracks the interactive suite separately, including on headless runners.
set -euo pipefail
config="$1"
out="$2"
app="$3"
mode="${DESKPILOT_WINDOW_TEST:-0}"
report() {
  echo "DeskPilot $config · $1"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    echo "- DeskPilot $config · $1" >> "$GITHUB_STEP_SUMMARY"
  fi
}
skip() {
  report "5 window tests skipped ($1)"
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then echo "::notice::5 window tests skipped ($1)"; fi
  exit 77
}
case "$mode" in
  0) skip "set DESKPILOT_WINDOW_TEST=1 on an interactive Mac" ;;
  auto|1) ;;
  *) echo "Expected DESKPILOT_WINDOW_TEST=0, 1 or auto" >&2; exit 2 ;;
esac
# GitHub's hosted Intel VMs can return a placeholder MTLDevice. Loading a
# metallib on that device aborts inside MTLLoader before Swift can catch it.
# Keep strict runs and real Intel Macs on the full test path.
if [[ "$mode" == auto && "${RUNNER_ENVIRONMENT:-}" == github-hosted && "${RUNNER_ARCH:-}" == X64 ]]; then
  skip "GitHub-hosted Intel VM has no usable Metal GPU for loading the dashboard shader"
fi
if swift -e '
  import AppKit
  import Metal
  guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
        session[kCGSessionOnConsoleKey as String] as? Bool == true,
        !NSScreen.screens.isEmpty, MTLCreateSystemDefaultDevice() != nil else { exit(77) }
'; then
  :
else
  rc=$?
  if [[ "$rc" == 77 && "$mode" == auto ]]; then skip "no interactive session or Metal device"; fi
  report "window test preflight failed (requires a graphical login and Metal)"
  exit 1
fi
log="$out/window-tests.log"
export DESKPILOT_WINDOW_TEST=1 DESKPILOT_TEST_APP="$app"
if ! swift test --skip-build --configuration "$config" --scratch-path "$out/swiftpm" \
    --filter QuickWindowSmokeTests 2>&1 | tee "$log"; then
  report "window tests failed"
  exit 1
fi
for name in testDashboardOnlyReadings testDashboardLampContours \
    testLiveNetworkCardSamplesBothDirectionsAfterReopening testMetricPickersInDashboardLayer testMenuWindow; do
  if ! grep -Eq "QuickWindowSmokeTests[ .]${name}[^[:alnum:]_].*passed" "$log"; then
    report "missing a passing result for $name"
    exit 1
  fi
done
report "5/5 window tests passed, including both Magic Lamp contours"
