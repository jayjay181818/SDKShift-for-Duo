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
clang -fobjc-arc -fblocks -Wall -Wextra -Werror Sources/FDBackupStore.m Tests/BackupStoreChecks.m -ISources -framework Foundation -o "$CHECK_DIR/backups"
"$CHECK_DIR/backups"
clang -fobjc-arc -fblocks -Wall -Wextra -Werror Sources/FDBackupStore.m Sources/FDBackedUpWrite.m Tests/BackupTransactionChecks.m -ISources -framework Foundation -o "$CHECK_DIR/backup-transactions"
"$CHECK_DIR/backup-transactions"
clang -fobjc-arc -fblocks -Wall -Wextra -Werror Sources/FDStoreParser.m Sources/FDScanControl.m Tests/BackupReadChecks.m -ISources -framework Foundation -o "$CHECK_DIR/backup-read"
"$CHECK_DIR/backup-read"
python3 Tests/check_localizations.py
python3 Tests/check_publication.py
git diff --check
