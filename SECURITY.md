# Security and privacy reporting

This is an experimental tool that accesses LaunchServices using a sandbox-escape proof of concept. Supported OS builds and cache layouts can change. Do not attach provisioning profiles, signing keys, complete app inventories, raw device backups or unredacted reports to public issues.

For a sensitive issue, use this fork's GitHub private vulnerability reporting when enabled. For ordinary reproducible bugs, open an issue with OS/app versions, expected/actual behavior and a synthetic or redacted reproduction. Avoid publishing exploit expansions or personal diagnostic material in the initial report.

The release checks cover local invariants and builds; they are not a guarantee that arbitrary system database changes are safe. Review queued changes, keep recovery data, and validate target-app behavior after a full restart.
