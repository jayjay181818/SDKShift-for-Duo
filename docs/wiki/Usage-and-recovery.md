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

SDKShift cannot infer a true original SDK from an already modified tag. Restore using that tool first. Alternatively, **Recover from backup** accepts a manually verified original SDK for the exact bundle ID from a backup made before the external change. Acknowledge verification, review the before/after target, dry-run and confirm. Never guess the original value.

Only a successful write clears the stale restore marker; failed writes and dry runs retain it. Later customisations use the recovered value as baseline. This workflow does not import a whole system database or prove a developer build SDK.

## Operational limits

The inherited writer updates LaunchServices SDK fields and the store checksum; it does not recompile or re-sign target apps. Full reboot is the supported workflow; a respring is not a validated cache invalidation protocol. Cache access depends on `worse_query`, supported LaunchServices layouts and the specific iOS build.

Database backups from the inherited engine are supplementary: only the latest five are retained, backup creation failure does not currently abort an apply, and there is no complete in-app backup restoration workflow. Preserve independent recovery records and device backups; do not treat the engine backup message as proof that a recoverable backup exists. Hardening this path is a recommended follow-up, not a 2.0 change.
