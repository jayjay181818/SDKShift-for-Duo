# SDKShift for Duo 2.0.0

SDK statistics and adoption history are now built into SDKShift, with local snapshots, requested hourly background checks, exports and an app-by-app SDK 27.1 changelog.

Slide a finger across the continuous orange/cyan adoption chart to inspect a recorded day. The readout shows its actual scan time plus counts and percentages below 27.1, at 27.1 or newer, and Unknown. Pointer hover and VoiceOver adjustment are supported. Current tags include overrides; readable build SDK evidence is a separate measure. These figures describe SDK metadata, not guaranteed app optimisation or display compatibility.

## Baseline and PRs

Based on upstream **1.0.2**, commit `b3d22e09bc6f5466af5c79712ff85e267ba11179`. Local 1.2.0/build 5 installations were development builds. Version **2.0.0 / build 6** is released after the fork PRs merge:

1. [Statistics, history and background collection](https://github.com/jayjay181818/SDKShift-for-Duo/pull/1)
2. [Graph scrubbing, hover and app counts](https://github.com/jayjay181818/SDKShift-for-Duo/pull/2)
3. [Documentation, privacy and major release preparation](https://github.com/jayjay181818/SDKShift-for-Duo/pull/3)

See [CHANGELOG.md](../CHANGELOG.md) and [UPSTREAM-CHANGES.md](UPSTREAM-CHANGES.md) for the full inherited/new feature distinction. No PR was opened against the original repository.

## Installation and privacy

The release IPA is **unsigned**. Sign it with your own certificate and authorised App Group. For an in-place update retain the same bundle ID and team, and preserve recovery records before uninstalling. Source, build instructions and license notices accompany the release tag; personal provisioning files are excluded. Published screenshots use synthetic data. New commits use a GitHub no-reply email; the fork remains linked to its public account.

Background delivery was verified on a connected phone through saved background snapshots and successful attempt records without reopening the app. iOS still controls scheduling; checks are requests, not hourly guarantees. The phone update preserved recovery and statistics data and was left unopened.

## Validation and limits

Standalone model/storage/export/background suites, malformed Mach-O and cancellation checks, nine-locale coverage, local unsigned Debug simulator and Release device builds passed. A native simulator drag changed the selected observation and counts as expected; screenshot fixtures include a gap and a regression. Pointer hover and VoiceOver adjustment were not independently exercised with hardware input.

Release artifact inspection checks neutral identifiers, excluded provisioning/signing files and known personal markers. `SHA256SUMS` records asset checksums. Inspect detailed exports before sharing: they contain app identities. SDK metadata alone does not establish display compatibility. Licensing provenance and the maintainer's redistribution-permission confirmation are in [LICENSING.md](LICENSING.md).

## Recommended follow-up

Harden inherited backup handling: stop writes when backup creation fails, retain an initial recovery baseline, and provide a tested restore workflow. Longer-term, consider a configurable history-retention/archive policy and broader device/OS accessibility testing. These are separate changes, not features claimed in 2.0.
