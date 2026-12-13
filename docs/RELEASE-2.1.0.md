# SDKShift for Duo 2.1.0

Build **8** adds verified backups and backup-file recovery, and includes the adoption filtering follow-up merged after 2.0.1.

- Adoption charts and the Apps overview default to independent **Build SDKs**. Missing executable-header evidence remains Unknown; raw Current tags remain selectable.
- A saved **Include SDKShift overrides in changelog** toggle starts off. The changelog count, list and CSV share that filter. Legitimate build-SDK crossings remain visible, and raw scan history is preserved.
- Live writes require synced, byte-verified backups. A retained per-cache baseline has SHA-256 integrity metadata; successful operations retain five rolling copies. Failures never prune existing copies, and legacy files remain untouched.
- **Recover from backup** can read the exact app's SDK from a selected raw backup. Reading is bounded and read-only. The user must confirm the pre-change source, queue, dry-run and explicitly apply; whole database replacement is never performed.

The initial baseline means the first cache this version backed up, not necessarily an untouched original. A backup hash detects corruption, not deliberate replacement of both files. SDK metadata does not prove UI compatibility, and background delivery remains controlled by iOS.

The release IPA is unsigned. Source, licensing notices and SHA256SUMS accompany this tag. Use your own signing identity and compatible App Group, keep app identity stable for in-place updates, and preserve recovery records and history. No credentials, personal signing profiles, device backups or diagnostics are included. Historical non-secret signing identifiers and inherited author attribution remain in Git history.
