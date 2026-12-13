# Usage and recovery

The four tabs are Apps, Statistics, History and About. Apps retains the inherited per-app/bulk custom targets, modified/other groups, search, filters, natural/script-aware sorting and pending-change review. History is the operation journal; Statistics is a separate scan archive.

1. Scan; a deliberate manual scan clears pending changes.
2. Queue custom per-app targets or **Set SDK for all apps**. The bulk queue ignores search and filters and covers scanned apps in both groups. Review change, skip and downgrade counts.
3. Run **Check without writing** and inspect access, layout and lock results.
4. Confirm **Apply changes**, then fully restart the iPhone.
5. Verify the target app on both displays and orientations. A tag alone cannot validate compatibility.
6. Use **Restore** only when SDKShift has a matching original-value record. Apply the queued restore and restart.

Automatic refresh defers while changes are pending. Failed writes retain recovery information. App updates or database rebuilds can remove overrides, and recorded originals may predate updates. Keep recovery records before deleting the app.

## Changes made by another tool

SDKShift cannot infer a true original SDK from an already modified tag. Restore using that tool first. Alternatively, open **Recover from backup** for the app and choose **Read SDK from backup file**. Select the raw `.csstore` file made before the change. The reader validates supported record layouts and looks up the exact bundle ID, then fills in that app's SDK only. It rejects unsupported, ambiguous, oversized and unsafe files. Reading a file does not queue or apply a change.

Review the selected filename and SDK. Confirm that the file predates this app's change using the verification checkbox; file selection alone cannot prove that. Then queue the recovery, run **Check without writing**, review the result and explicitly **Apply changes**. Restart afterwards. You can still enter a manually verified value when using an older backup workflow. Never guess the original value.

Only a successful write clears the stale restore marker; failed writes and dry runs retain it. Later customisations use the recovered value as baseline. This workflow does not import a whole system database or prove a developer build SDK.

## Operational limits

The inherited writer updates LaunchServices SDK fields and the store checksum; it does not recompile or re-sign target apps. Full reboot is the supported workflow; a respring is not a validated cache invalidation protocol. Cache access depends on `worse_query`, supported LaunchServices layouts and the specific iOS build.

## Verified database backups

Since 2.1, every real write requires a synced, byte-verified copy of the exact pre-write cache. Failure to create, sync or verify it aborts before the system database is written. The live cache is locked and rechecked after backup I/O; a changed cache requires scanning and trying again. Dry runs do not create or prune backups.

Managed backups live in a dedicated per-cache folder inside `Documents/Backups`. Each folder keeps `baseline.csstore` and its SHA-256 integrity sidecar permanently, plus five rolling `snapshot-*.csstore` copies after successful writes. Failed operations never trigger pruning. Older legacy files and other caches are left untouched. A baseline is the first verified cache seen by this version; it can already contain older overrides, so it is not a claim about an app's true developer SDK.

Use Files to copy backups somewhere safe; they contain app inventory data. If a baseline or its integrity file is missing or corrupt, writes stop rather than silently replacing it. Preserve/export the damaged folder for investigation before moving it aside to start a new baseline. Hashes detect corruption; they cannot authenticate a backup if someone deliberately replaces both the data and its hash.

The recovery flow reads a selected app's value and routes it through the normal validated writer. It never copies an old database over the live one, which could erase unrelated updates or install records. Preserve independent device backups and recovery preferences as well. A failed rolling-backup cleanup is logged after a successful apply and retains extra copies; it does not report that the already-verified system write failed.
