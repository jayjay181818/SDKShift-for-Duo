# Changes from the upstream baseline

Baseline: [SDKShift 1.0.2](https://github.com/beinglida/SDKShift-for-Duo/commit/b3d22e09bc6f5466af5c79712ff85e267ba11179), full SHA `b3d22e09bc6f5466af5c79712ff85e267ba11179`. All fork additions are listed in [CHANGELOG.md](../CHANGELOG.md). Compare Git history from this SHA to `v2.0.0` for the exact source diff.

| Area | Baseline behavior | Fork change | Primary files |
| --- | --- | --- | --- |
| Engine evidence | Reads mutable SDK tags | Adds accessible executable build SDK and app version/build evidence | FDEngine, BuildSDK |
| Background safety | Foreground reader/discovery | Cancellation/deadline control; cached-path-only background reads | FDScanControl, BackgroundSampling, CacheGateway |
| Lifecycle | Scan on launch | Coalesced foreground scans, pending-edit deferral and background captures | ShiftWorkspace, ShiftInterface, BackgroundRefresh |
| Storage | Recovery and activity preferences | Separate compact statistics archive, migration, bounds and retries | SDKStatistics |
| Statistics | No statistics page | Overview, buckets, distribution, history, comparisons and exports | SDKStatistics, StatisticsInterface |
| Threshold | No historical threshold UI | Fixed 27.1 groups, continuous chart, app crossings and filtered CSV | SDKStatistics, StatisticsInterface |
| Inspection | No historical chart | Finger drag/hover, nearest actual day, time/count/percentage readout, accessibility adjustment | SDKSupportHistory, StatisticsInterface |
| Demo | No statistics fixture | Simulator-only synthetic histories and sample banner | StatisticsDemo |
| Packaging | Deletes whole build directory | Unique unsigned build directory, neutral signing, broader ignores | project.yml, project.pbxproj, entitlements, build script |
| Documentation/checks | Upstream README/model checks | Fork README/wiki/changelog/screenshots, CI and additional suites | docs, Tests, .github |

Unchanged inherited functionality includes the SDK writer and recovery workflow, bulk targeting, external recovery, cache discovery fixes, sorting, language selection and icon. The background reader reuses the same attributed engine; it is not an independent replacement.

## PR organisation

Changes are grouped by dependency and verified as complete units: statistics/history/background foundation and threshold views; interactive graph inspection; privacy, documentation, packaging and 2.0 release preparation. The final version/tag is created only after the PRs merge. PR links are recorded in the release notes.
