#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
CHECK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/sdkshift-checks-XXXXXX")"
trap 'rm -rf "$CHECK_DIR"' EXIT
swiftc -module-cache-path "$CHECK_DIR/modules" -parse-as-library Sources/BackgroundSampling.swift Sources/ShiftWorkspace.swift Sources/SDKStatistics.swift Tests/WorkspaceChecks.swift -o "$CHECK_DIR/workspace"
"$CHECK_DIR/workspace"
swiftc -module-cache-path "$CHECK_DIR/modules" -D STATISTICS_CHECKS -parse-as-library Sources/SDKStatistics.swift Tests/StatisticsChecks.swift -o "$CHECK_DIR/statistics"
"$CHECK_DIR/statistics"
clang -Wall -Wextra -Werror Sources/BuildSDK.c Tests/BuildSDKChecks.c -o "$CHECK_DIR/build-sdk"
"$CHECK_DIR/build-sdk"
clang -fobjc-arc -fblocks -Wall -Wextra -Werror Sources/FDScanControl.m Tests/ScanControlChecks.m -framework Foundation -o "$CHECK_DIR/scan-control"
"$CHECK_DIR/scan-control"
python3 Tests/check_localizations.py
python3 Tests/check_publication.py
git diff --check
