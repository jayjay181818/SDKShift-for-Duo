# Screenshots and UI evidence

These are native iPhone Duo simulator screenshots of the Debug-only `--statistics-preview` fixture. Every app name/identifier and history value is synthetic. The visible sample-data banner distinguishes the fixture from a real device inventory. These are not HTML mockups and do not show a maintainer's installed apps.

| File | Demonstrates |
| --- | --- |
| `screenshots/adoption-inspection.png` | 30-day continuous chart with a selected recorded day, actual fixture time, and group counts/percentages |
| `screenshots/threshold-changelog.png` | Individual sample apps crossing 27.1 with SDK transitions and observation intervals |
| `screenshots/adoption-90-days.png` | One continuous chart across a longer history, with the same inspection readout |

Run a Debug simulator build with `--statistics-preview`, optionally `--statistics-preview-days=90`. Capture through the device UI after opening Statistics. Release and physical-device builds cannot enable this fixture. UI verification covered an actual horizontal drag changing the selected date/counts/percentages; pointer hover and VoiceOver adjustment are implemented but were not independently exercised with hardware input.

The standalone checks cover single-point and empty histories, nearest-day snapping, endpoints, gap ties, missing scans, Unknown counts, daylight-saving changes and retained observation times. Screenshots demonstrate layout and interaction state; they do not prove compatibility of third-party apps or background scheduling.
