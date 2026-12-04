# Background collection

**Request hourly checks** requests an iOS `BGAppRefreshTask` no earlier than one hour after scheduling. It is enabled by default and can be disabled in Statistics. iOS decides when or whether to deliver a task; this is not an hourly timer.

Open the installed app once and complete a successful foreground scan. Keep Background App Refresh enabled and avoid force quitting. Signing expiry, Low Power Mode, protected files, unavailable cache paths and iOS scheduling decisions can delay or prevent collection.

Statistics displays availability, the requested earliest date, last saved background scan and up to 100 actual attempt outcomes. A `background` snapshot and a successful attempt are evidence of execution. Opening the app only creates foreground evidence and does not prove background delivery. On-device verification for this release observed successful scheduled background scans; this does not guarantee delivery on every OS/device or every hour.

The background reader uses the cache path discovered in the foreground, skips root enumeration and inode discovery, and checks cancellation and a roughly 22-second deadline. It skips queued edits or active operations, and **never applies SDK changes or writes recovery intent**. Failed, locked, expired and skipped attempts do not invent snapshots. The next successful foreground scan repairs stale cache discovery. Synchronous OS services may still be interrupted by iOS.

Existing pending requests are retained on reopening to avoid continually delaying eligibility. Successful observations keep the `background` reason in exports. Background settings, attempts and statistics remain local.
