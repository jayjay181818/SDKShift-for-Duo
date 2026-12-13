# SDKShift for Duo

[![Checks](https://github.com/jayjay181818/SDKShift-for-Duo/actions/workflows/checks.yml/badge.svg)](https://github.com/jayjay181818/SDKShift-for-Duo/actions/workflows/checks.yml)

Change app SDK tags and track SDK adoption over time, locally on your iPhone.

This fork starts from [beinglida/SDKShift-for-Duo 1.0.2](https://github.com/beinglida/SDKShift-for-Duo/commit/b3d22e09bc6f5466af5c79712ff85e267ba11179). **2.1.0** adds verified backups and backup-file recovery, plus build-SDK chart defaults and changelog override filtering. Version 2.0 introduced statistics, background observations, interactive adoption charts and the app-by-app 27.1 changelog. See the [complete changelog](CHANGELOG.md) and [upstream comparison](docs/UPSTREAM-CHANGES.md).

SDKShift changes the SDK metadata in LaunchServices; it does not recompile apps, add APIs, or prove display compatibility. System database access depends on the inherited `worse_query` exploit and the iOS version. Signing enables installation; it does not grant arbitrary system access.

## What is new in 2.1

- **Verified backups:** live writes stop if a synced, byte-verified backup cannot be created. The first baseline is retained separately from five recent snapshots; older legacy files are preserved.
- **Backup-file recovery:** read an app's SDK from a selected raw backup, confirm its pre-change source, then queue, check and apply through the normal writer. Whole databases are never replaced.
- **Adoption filtering:** charts default to independent build SDKs. A saved toggle hides recorded SDKShift overrides from the current-tag changelog, count and CSV by default. Raw history stays intact.

## Statistics introduced in 2.0

- **Statistics:** counts and percentages by SDK, exact/minor grouping, and app lists for each bucket.
- **Separate evidence:** current tags include overrides; build SDKs come from accessible executable headers. Missing evidence stays **Unknown**.
- **Adoption history:** one filled chart, orange below 27.1 and cyan for 27.1+, with grey for unknowns. Choose 7/30/90 days or all history.
- **Interactive inspection:** slide a finger over the chart, or hover with a pointer, to see the recorded scan time and app counts and percentages on each side. VoiceOver adjustment moves between recorded days.
- **App changelog:** see individual apps reaching 27.1 or dropping below it, SDK and app version changes, the observation interval, and override markers.
- **Background observations:** request hourly checks, view actual attempts and saved scans. iOS controls delivery and can delay or skip requests.
- **Local exports:** summary, app details, 27.1 groups and changelog CSV; aggregate or detailed JSON. No automatic upload.

## Screenshots

Native simulator captures use synthetic sample apps, never a personal app inventory. See the [screenshot guide](docs/SCREENSHOTS.md).

| Adoption and inspection | App threshold changelog |
| --- | --- |
| ![Sample adoption graph and selected observation](docs/screenshots/adoption-inspection.png) | ![Sample per-app 27.1 threshold changelog](docs/screenshots/threshold-changelog.png) |

## Install and build

Requires macOS, Xcode 27.2 with the iOS SDK, and iOS 27.0 or newer. Exploit functionality varies by OS build; a successful compilation does not prove writes will work on your phone.

Build from source with your own signing identity and an App Group. The repository contains neutral example identifiers and no personal provisioning configuration. See [building and signing](docs/wiki/Building-and-signing.md).

```sh
./build-unsigned-ipa.sh
```

The script creates a unique `build/unsigned-*/SDKShift-unsigned.ipa` without deleting other build folders or device backups. [Releases](https://github.com/jayjay181818/SDKShift-for-Duo/releases) provide unsigned artifacts when available; they must be signed with your own certificate and App Group before installation. Free development profiles require periodic renewal, commonly every seven days. Updating in place with the same bundle ID and team preserves the app container; back up recovery records before uninstalling.

## Use

1. Scan and review the observed app list.
2. Queue a per-app SDK target or a bulk target. Review every pending change.
3. Run **Check without writing** and inspect the report.
4. Confirm **Apply changes**, then fully restart the iPhone.
5. Test the target app. Queue and apply **Restore** to use a matching saved original value.

A higher SDK tag does not make an app compatible with newer APIs. A manual scan clears queued selections; automatic refresh waits for pending edits. SDKShift cannot infer an original value written by another tool. See [usage and recovery](docs/wiki/Usage-and-recovery.md).

## Documentation

- [Wiki home](docs/wiki/Home.md) · [GitHub wiki](https://github.com/jayjay181818/SDKShift-for-Duo/wiki)
- [Statistics, graph inspection and exports](docs/wiki/Statistics-and-exports.md)
- [Background collection](docs/wiki/Background-collection.md)
- [Privacy](docs/wiki/Privacy.md) · [security reporting](SECURITY.md)
- [Development and checks](CONTRIBUTING.md) · [release notes](docs/RELEASE-2.1.0.md)
- [中文简介](README.zh-CN.md)

## Attribution and licensing

The app builds on SDKShift 1.0.2 by beinglida and the ForceDuoApp-derived cache engine. `worse_query` retains its original copyright and **GPL-3.0-or-later** notice; the license text is bundled in [LICENSES](LICENSES/GPL-3.0-or-later.txt). The upstream projects do not supply a project-wide license. Redistribution permission for this fork was confirmed by its maintainer; this is not a blanket license grant to downstream users. See [licensing and provenance](docs/LICENSING.md) before redistributing.
