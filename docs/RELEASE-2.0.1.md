# SDKShift for Duo 2.0.1

Maintenance release, build **7**, with the same application behavior and history format as 2.0.0.

- Repeatable publication checks for common credentials, personal paths, contact emails, local artifacts and neutral signing defaults.
- Updated paid-account signing and data-preserving update guidance. Development provisioning and TestFlight build lifetimes are separate.
- Current source and unsigned release contents audited before publication. Personal certificates, profiles, keys, device backups, diagnostic logs and app inventories are excluded. Existing upstream attribution is preserved; older Git history still contains non-secret signing identifiers.

The IPA is unsigned and requires your own signing identity and authorized App Group. Keep the existing bundle ID, team and compatible App Group for an in-place update; back up recovery records and history first. Source and licensing notices accompany this tag, with asset checksums in `SHA256SUMS`.

This release does not change override handling in charts. Adoption filtering is a separate follow-up. Current tags can include manual overrides; build SDKs remain independent executable-header evidence. SDK tags alone do not prove display compatibility, and iOS controls background delivery.
