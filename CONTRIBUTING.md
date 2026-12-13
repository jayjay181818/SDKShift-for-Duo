# Contributing

Target this fork; no PR to the original repository is required. Keep unrelated changes separate, preserve upstream notices and use a GitHub no-reply author/committer email if you want to keep your personal email private.

Use Xcode 27.2 on macOS. Update both `project.yml` and the checked-in Xcode project for build setting/file changes. Keep user-visible strings in all nine `.lproj` files and register statistics keys in `Tests/statistics_localization_keys.json`.

```sh
./Tests/run-checks.sh
xcodebuild -project SDKShift.xcodeproj -scheme SDKShift -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/ci-simulator CODE_SIGNING_ALLOWED=NO build
```

The standalone checks cover recovery/queue/lifecycle invariants, background cancellation/isolation, malformed Mach-O input, history migrations/bounds/retries, exports, threshold crossings and nearest-point inspection. Backup checks exercise storage/readback/sync failures, baseline integrity and retention, fail-closed write ordering, malformed record layouts and read-only file recovery. Coordinated file tests need access to macOS's file-coordination service. Validate UI changes with the explicit synthetic simulator preview. Do not use private app inventories in screenshots or fixtures.

Before pushing, inspect staged files and author/committer identities; do not commit local signing configuration, profiles, device backups, reports, app inventories or exports. `git diff --check` and ignore checks supplement review; they cannot guarantee that every possible identifier has been removed. See docs/LICENSING.md before redistribution.
