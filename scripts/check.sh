#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
mkdir -p .build/logs
swift test --scratch-path .build/r1-core -j 2 2>&1 | tee .build/logs/core-tests.log
xcodegen generate
xcodebuild -project "Lite Paste.xcodeproj" -scheme "Lite Paste" -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath .build/r1-xcode \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | tee .build/logs/build.log
if [[ "${R1_PERFORMANCE_TESTS:-0}" == 1 ]]; then
  python3 Verification/check-panel-presentation.py 2000 --verify
  .build/panel-presentation-probe 60 --images --verify
  python3 Verification/check-thumbnails.py
  python3 Verification/check-resource-worker.py
  python3 Verification/check-scroll-invalidation.py
  python3 Verification/check-filter-interaction.py --large-images --keyboard-handlers --verify
fi
if [[ "${R1_SETTINGS_TESTS:-0}" == 1 ]]; then
  python3 Verification/check-settings.py
fi
if [[ "${R1_UI_TESTS:-0}" == 1 ]]; then
  xcodebuild -project "Lite Paste.xcodeproj" -scheme "Lite Paste" -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath .build/r1-xcode \
    -test-timeouts-enabled YES -maximum-test-execution-time-allowance 60 \
    CODE_SIGNING_ALLOWED=NO test 2>&1 | tee .build/logs/ui-tests.log
fi
