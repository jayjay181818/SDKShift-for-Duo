# Statistics, adoption history and exports

The Statistics page measures the apps returned by the supported scanner, not a guaranteed complete installed-app inventory. Switch between **Current tags** (mutable and including overrides) and **Build SDKs** (accessible executable header evidence). Unreadable or unsupported build evidence is **Unknown**; an old restore value is not substituted for it. Neither metric proves display compatibility or optimisation.

## Inspect the adoption chart

The fixed threshold is **27.1.0**. Orange represents older SDKs, cyan represents 27.1 and newer, and grey represents unknowns. All shares use the full observed app count as denominator. As the 27.1+ share increases, the boundary moves down and the cyan region grows.

Slide your finger across the chart, tap a point, or hover with a pointer. The marker snaps to a recorded day. The readout shows the **actual scan timestamp**, **number of apps** and **percentage** in each of the three groups. The selected readout remains after a drag. VoiceOver's adjustable action moves between recorded days. Measurement or period changes reset selection.

The chart uses each day's last actual scan. Unscanned days connect visually without invented values; inspection snaps to the nearest recorded day and never reports interpolated counts. With one day, the chart shows a single composition. More days extend one continuous 0–100% chart; 7/30/90 days and all-history filters control the date span. The observation table and exports retain all scans, including multiple scans per day.

![Native sample chart and inspection](../screenshots/adoption-inspection.png)

## Individual app changes

Open **SDK 27.1 changelog** to see apps reaching the threshold and later dropping below it. Consecutive scans are compared, so intermediate changes remain visible even when period endpoints match. A scan just before the selected period can supply its baseline.

Each entry retains SDK transitions, available app version/build metadata, the interval between observations, and the scan reason. Current-tag events show matching SDKShift restore markers where present. These markers do not establish who changed a tag. Newly observed/reappearing apps and Unknown-to-known evidence are not inferred threshold crossings. Times are observation times, not exact update times.

![Native sample app changelog](../screenshots/threshold-changelog.png)

## Local history and export

History lives in `Library/Application Support/SDKStatistics/history-v1.json`, separate from recovery preferences. Schema v2 shares unchanged inventory states while preserving every scan UUID, timestamp and reason. Legacy histories migrate atomically with a backup. Corrupt/unsupported files are preserved. Save errors retain unsaved observations in memory for retry; export the session before closing if saving fails.

Protective limits are 64 MiB, 50,000 scans and one million app entries across distinct inventory states. Reaching a limit reports a save failure and preserves history rather than silently pruning it.

- Summary CSV uses the selected metric/grouping for every scan.
- 27.1 groups CSV exports aggregate fixed-threshold history.
- App details CSV contains app names, identifiers and evidence.
- JSON defaults to aggregates; app identities require opting in.
- Changelog CSV follows the selected metric, period and direction filter and includes app identities.

Exports use UTC timestamps and provenance/coverage fields; spreadsheet text is escaped. Review detailed exports before sharing. No statistics are uploaded automatically.
