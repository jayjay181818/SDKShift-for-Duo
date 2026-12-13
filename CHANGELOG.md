# Changelog

## 2.1.0 — 2026-12-13

Build **8**. History and recovery preferences retain their existing formats.

- Default Statistics to Build SDKs and use executable header evidence in the Apps overview. Current tags remain selectable.
- Hide recorded SDKShift overrides by default in the Current tags changelog. The saved setting also controls the count and changelog CSV. Raw history is unchanged.
- Require a synced, byte-verified pre-write backup before any live SDK write. Backup failures abort the operation. Recheck the named cache and its bytes after backup creation.
- Retain the first verified baseline per cache with SHA-256 integrity metadata, plus five rolling snapshots after successful writes. Legacy backups and other caches remain untouched; failed operations never trigger pruning.
- Read an app's SDK directly from a selected backup file in **Recover from backup**. Supported layouts, exact app identity, file type and size are validated. The user still confirms the pre-change source, queues the recovery, runs a dry run and explicitly applies it; no whole database replacement occurs.
- Add deterministic storage-failure, write-gating, retention, parser and read-only recovery tests, with synthetic fixtures only.

## 2.0.1 — 2026-12-13

Maintenance release; build **7**. App behavior and the history format are unchanged from 2.0.0.

- Add a repeatable publication check for neutral signing defaults, local artifacts, common credentials, personal home paths and contact emails. Matches are reported without exposing their values.
- Document paid development signing, TestFlight's separate 90-day build lifetime, and data-preserving updates.
- Re-audit current release sources and unsigned packaging. Historical fork commits still contain non-secret signing identifiers; inherited authorship remains intact. Current-tree checks do not erase Git history or make a public GitHub account anonymous.

## 2.0.0 — 2026-12-04

First major release of this fork, based on upstream **1.0.2**, commit `b3d22e09bc6f5466af5c79712ff85e267ba11179`. Local 1.2.0/build 5 installations were development builds, not upstream releases. Release build: **6**.

### Added

- Statistics tab and Apps overview, with SDK counts, percentages, distribution tables and app bucket drill-down.
- Read-only arm64 iOS Mach-O build SDK evidence, app version/build metadata, bounds checking and explicit Unknown values for unavailable evidence. Build SDK, mutable tags and restore records remain separate.
- Snapshot capture after successful launch, foreground, manual, apply/restore, recovery and background scans. Queued edits defer automatic refresh; failed scans keep the last inventory.
- Versioned, compact local history with shared inventory states, preserved scan IDs/times/reasons, atomic migration/backups, safe load failure and save retries.
- Optional hourly background refresh requests with availability, eligibility, saved-scan and attempt history. Bounded cancellation-aware reads use the foreground-discovered path and never apply SDK changes.
- Fixed 27.1 groups with counts and percentages, current/build measurement switch and 7/30/90-day/all-history ranges.
- Continuous orange/cyan adoption chart with a separate Unknown band, adaptive date axis and one-point history handling. The latest actual scan per day sets the boundary; connecting gaps adds no observations.
- Finger scrubbing and pointer hover with a snapped day marker, actual scan timestamp, app counts and percentages for older, 27.1+ and Unknown groups. Inspection remains selected after dragging; VoiceOver can adjust between observations.
- Per-app 27.1 changelog derived from consecutive scans, including regressions, exact SDK transitions, available app version/build changes, observation intervals and override evidence. Direction filters and filtered CSV export are included.
- Summary, detailed app, threshold-group and changelog CSV, and aggregate/detailed JSON with UTC/provenance fields and spreadsheet-safe text.
- Simulator-only synthetic preview fixtures for 1/2/30/90 days and screenshot capture, unavailable on physical devices and Release builds.
- Regression checks for statistics, storage, migration, exports, background safety, build evidence and graph selection; statistics strings across nine locales.

### Release preparation

- Neutral source signing defaults and bundle-derived background identifier; personal signing overrides, device backups, exports, credentials and build outputs excluded from Git.
- Unsigned packaging now uses a unique output directory, preserves existing backups, and accompanies the binary with license/provenance and exact tagged-source links.
- Updated fork links, removed inherited contact-email UI, documented provenance, privacy, build steps, recovery, screenshots and wiki pages; added CI and contribution/security guidance.
- GitHub PR history records the feature and release changes in this fork only. No upstream PR is required.

### Inherited from 1.0.2

Per-app and bulk custom targets, downgrades, dry runs, original-value recovery, verified external recovery, dynamic signed App Group detection, cache discovery fixes, natural/script-aware sorting, nine languages and the existing icon. These are credited upstream features, not new work in 2.0.

### Limits

SDK versions do not establish display compatibility. Readable build evidence can be incomplete. Background timing is controlled by iOS. Force quitting, expired signing, Low Power Mode or restricted protected files can prevent sampling. No automatic system SDK writes occur on launch or during collection. History begins with recorded scans; past adoption cannot be reconstructed.
