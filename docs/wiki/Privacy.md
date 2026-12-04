# Privacy

SDKShift does not implement an analytics upload service, remote SDK lookup, icon downloads or automatic reporting. App lists, recovery records, engine reports and SDK history remain in the app container. Optional About/credits links open external sites only when selected.

Detailed statistics and changelog exports contain app names and bundle identifiers. Engine reports can contain local paths and identifiers. Aggregate exports omit per-app identities but still reveal scan times and SDK distributions. Review files before sharing them.

Source builds use neutral example bundle identifiers and no development team. Keep your real signing values in an ignored local xcconfig or outside the checkout. Git ignores build products, provisioning profiles, signing keys, certificates, local environment files, exports, backups and diagnostics. Ignoring a file does not remove it from existing history; inspect the staged manifest before publishing.

Release screenshots use a simulator-only synthetic fixture. Unsigned release artifacts contain no personal provisioning profile or signing identity. New fork commits use GitHub's no-reply address. A public fork remains associated with its public GitHub account, and inherited Git history retains original upstream author attribution. This is email privacy, not anonymity.
