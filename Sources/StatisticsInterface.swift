import SwiftUI
import Charts
import UniformTypeIdentifiers

private func sdkLabel(_ sdk: ReleaseTag?, grouping: SDKGrouping) -> String {
    guard let sdk else { return ShiftLanguage.text("Unknown") }
    return grouping == .minor ? "\(sdk.major).\(sdk.minor)" : sdk.description
}

struct StatisticsOverview: View {
    @Environment(ShiftWorkspace.self) private var workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Build SDKs", systemImage: "chart.bar.xaxis").font(.headline)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            if let snapshot = workspace.statistics.snapshots.last {
                let buckets = snapshot.distribution(metric: .build, grouping: .minor)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { counts(snapshot, buckets: buckets) }
                    VStack(alignment: .leading, spacing: 4) { counts(snapshot, buckets: buckets) }
                }
                let ready = snapshot.supportDistribution(metric: .build).first { $0.group == .ready }
                HStack {
                    Text("SDK 27.1 and newer").foregroundStyle(.secondary)
                    Spacer()
                    Text((ready?.count ?? 0).formatted() + " · " + ((ready?.percentage ?? 0) / 100).formatted(.percent.precision(.fractionLength(1))))
                        .monospacedDigit()
                }.font(.caption)
                if let largest = buckets.first(where: { $0.count == buckets.map(\.count).max() }) {
                    HStack {
                        Text("Largest group").foregroundStyle(.secondary)
                        Spacer()
                        Text("SDK \(sdkLabel(largest.sdk, grouping: .minor)) · \(largest.count)").monospacedDigit()
                    }.font(.caption)
                }
                Text(snapshot.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Your first successful scan starts the history.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(.teal.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
    @ViewBuilder private func counts(_ snapshot: SDKSnapshot, buckets: [SDKBucket]) -> some View {
        Text("\(snapshot.apps.count) observed apps")
        Text("\(buckets.count) SDK groups").foregroundStyle(.secondary)
    }
}

private enum StatisticsRange: Int, CaseIterable {
    case week = 7, month = 30, quarter = 90, all = 0
    var title: String {
        switch self { case .week: "7 days"; case .month: "30 days"; case .quarter: "90 days"; case .all: "All history" }
    }
}

struct StatisticsScreen: View {
    @Environment(ShiftWorkspace.self) private var workspace
    @Environment(BackgroundRefreshCoordinator.self) private var background
    @State private var metric = SDKMetric.build
    @State private var grouping = SDKGrouping.minor
    @State private var range = StatisticsRange.month
    @State private var threshold = "27.1.0"
    @State private var includeAppDetails = false
    @State private var document: StatisticsDocument?
    @State private var exporting = false
    @State private var preparingExport = false
    @State private var exportType = UTType.commaSeparatedText
    @State private var exportName = "SDKShift-summary"
    @AppStorage("statistics.includeSDKShiftOverrides") private var includeOverrides = false
    @State private var changelog: (key: String, changes: [SDKThresholdChange])?

    private var changelogKey: String {
        "\(latest?.id.uuidString ?? "")-\(workspace.statistics.snapshots.count)-\(range.rawValue)-\(metric.rawValue)-\(includeOverrides)"
    }

    private var latest: SDKSnapshot? { workspace.statistics.snapshots.last }
    private var snapshots: [SDKSnapshot] {
        guard range != .all else { return workspace.statistics.snapshots }
        let start = Calendar.current.date(byAdding: .day, value: -range.rawValue, to: Date()) ?? .distantPast
        return workspace.statistics.snapshots.filter { $0.date >= start }
    }
    private var chartSnapshots: [SDKSnapshot] {
        let days = Dictionary(grouping: snapshots) { Calendar.current.startOfDay(for: $0.date) }
        return days.values.compactMap { $0.max { $0.date < $1.date } }.sorted { $0.date < $1.date }
    }
    private var thresholds: [ReleaseTag] {
        let observed = workspace.statistics.snapshots.flatMap { $0.apps.compactMap { metric == .current ? $0.currentSDK : $0.buildSDK } }
        return Set(observed.map { ReleaseTag(major: $0.major, minor: $0.minor, patch: 0) } + [workspace.defaultSDK, SDKSnapshot.supportCutoff]).sorted(by: >)
    }
    var body: some View {
        List {
            Section {
                Text("A history of the apps this scanner can observe. SDK versions alone do not prove display compatibility.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if workspace.refreshDeferred {
                    Label("Automatic refresh waits until pending changes are cleared.", systemImage: "pause.circle")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let issue = workspace.statisticsIssue {
                    Label { Text(LocalizedStringKey(issue)) } icon: { Image(systemName: "exclamationmark.triangle") }
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            if let latest {
                adoption(latest)
                overview(latest)
                backgroundSection
                Section("SDK distribution") {
                    Picker("Measure", selection: $metric) {
                        Text("Current tags").tag(SDKMetric.current)
                        Text("Build SDKs").tag(SDKMetric.build)
                    }.pickerStyle(.segmented)
                    Text(LocalizedStringKey(metric == .current
                         ? "Current tags include SDKShift overrides and changes made by other tools."
                         : "Build SDKs are read from accessible executable headers. Unreadable or unsupported bundles remain Unknown."))
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("Group SDK versions", selection: $grouping) {
                        Text("Major and minor").tag(SDKGrouping.minor)
                        Text("Exact version").tag(SDKGrouping.exact)
                    }
                    distribution(latest)
                }
                trends
                changes
                exports
            } else {
                backgroundSection
                Section {
                    ContentUnavailableView("No statistics yet", systemImage: "chart.bar.xaxis",
                                           description: Text("Your first successful scan starts the history."))
                    Button("Scan", systemImage: "arrow.clockwise") { Task { await workspace.scan() } }
                        .disabled(workspace.busy)
                }
            }
        }
        .navigationTitle("Statistics")
        .task(id: changelogKey) {
            await prepareChangelog()
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: exportType, defaultFilename: exportName) { result in
            if case .failure = result { workspace.notice = "The statistics export could not be saved. Try another location." }
            document = nil
        }
    }
    private var backgroundSection: some View {
        Section("Background collection") {
            Toggle("Request hourly checks", isOn: Binding(get: { background.enabled }, set: { background.setEnabled($0) }))
            Text(LocalizedStringKey(background.availability)).font(.caption).foregroundStyle(.secondary)
            Text("iOS can delay or skip checks. Open the app once after installing; avoid force-quitting it. A successful foreground scan prepares background access.")
                .font(.caption).foregroundStyle(.secondary)
            if let date = background.nextEligibleDate {
                LabeledContent("Requested no earlier than") { Text(date, format: .dateTime.month().day().hour().minute()) }
            }
            if let snapshot = workspace.statistics.snapshots.last(where: { $0.reason == .background }) {
                LabeledContent("Last saved background scan") { Text(snapshot.date, format: .dateTime.month().day().hour().minute()) }
            } else {
                Text("No background observation saved yet.").font(.caption).foregroundStyle(.secondary)
            }
            if let issue = background.schedulingIssue {
                Text(LocalizedStringKey(issue)).font(.caption).foregroundStyle(.orange)
            }
            if let attempt = background.attempts.first {
                LabeledContent("Last attempt") { Text(attempt.date, format: .dateTime.month().day().hour().minute()) }
                Text(LocalizedStringKey(attempt.outcome.title)).font(.caption).foregroundStyle(.secondary)
                NavigationLink("Background activity") {
                    List(Array(background.attempts.enumerated()), id: \.offset) { _, value in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(value.date, format: .dateTime.year().month().day().hour().minute())
                            Text(LocalizedStringKey(value.outcome.title)).font(.caption).foregroundStyle(.secondary)
                        }
                    }.navigationTitle("Background activity")
                }
            }
        }
    }
    private func adoption(_ snapshot: SDKSnapshot) -> some View {
        Section("SDK 27.1 adoption") {
            Text("27.1 is the fixed SDK threshold. These groups describe SDK versions, not proof of an app’s display behavior.")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Time range", selection: $range) {
                ForEach(StatisticsRange.allCases, id: \.self) { Text(LocalizedStringKey($0.title)).tag($0) }
            }.pickerStyle(.segmented)
            Picker("Measure", selection: $metric) {
                Text("Current tags").tag(SDKMetric.current)
                Text("Build SDKs").tag(SDKMetric.build)
            }.pickerStyle(.segmented)
            Text(LocalizedStringKey(metric == .current
                 ? "Current tags include SDKShift overrides and changes made by other tools."
                 : "Build SDKs are read from accessible executable headers. Unreadable or unsupported bundles remain Unknown."))
                .font(.caption).foregroundStyle(.secondary)
            if metric == .current {
                Toggle("Include SDKShift overrides in changelog", isOn: $includeOverrides)
                Text("When off, crossings with a recorded SDKShift override in either scan are hidden. Changes by other tools can’t be reliably identified.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(snapshot.supportDistribution(metric: metric)) { bucket in
                NavigationLink {
                    StatisticsAppsScreen(apps: snapshot.apps(in: bucket.group, metric: metric), title: ShiftLanguage.text(supportLabel(bucket.group)))
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(LocalizedStringKey(supportLabel(bucket.group)))
                            Spacer()
                            Text(bucket.count, format: .number).monospacedDigit()
                            Text(bucket.percentage / 100, format: .percent.precision(.fractionLength(1)))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        ProgressView(value: bucket.percentage, total: 100)
                            .tint(supportColor(bucket.group)).accessibilityHidden(true)
                    }.padding(.vertical, 3)
                }.accessibilityElement(children: .combine)
            }
            if !chartSnapshots.isEmpty {
                SDKSupportTrendChart(segments: SDKSupportHistory.trend(snapshots, metric: metric), metric: metric)
                    .id("\(range.rawValue)-\(metric.rawValue)")
                Text("The line connects recorded days, including days without a scan. The table and exports contain actual scans only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let changelog, changelog.key == changelogKey {
                NavigationLink {
                    SDKThresholdChangelogScreen(changes: changelog.changes, metric: metric)
                } label: {
                    LabeledContent("SDK 27.1 changelog", value: changelog.changes.count.formatted())
                }
            } else {
                ProgressView("SDK 27.1 changelog")
            }
            Text("See which apps reached 27.1 or dropped below it, including changes between the first and last scans.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @MainActor private func prepareChangelog() async {
        let records = workspace.statistics.snapshots
        let selectedMetric = metric
        let start = range == .all ? Date.distantPast
            : Calendar.current.date(byAdding: .day, value: -range.rawValue, to: Date()) ?? .distantPast
        let key = changelogKey
        let include = includeOverrides
        let computation = Task.detached(priority: .userInitiated) {
            SDKSupportHistory.changes(records, metric: selectedMetric, since: start, includeOverrides: include)
        }
        let result = await withTaskCancellationHandler {
            await computation.value
        } onCancel: {
            computation.cancel()
        }
        guard !Task.isCancelled, key == changelogKey else { return }
        changelog = (key, result)
    }
    private func overview(_ snapshot: SDKSnapshot) -> some View {
        Section("Latest observation") {
            LabeledContent("Observed apps", value: snapshot.apps.count.formatted())
            LabeledContent("Known build SDKs", value: snapshot.apps.filter { $0.buildSDK != nil }.count.formatted())
            LabeledContent("Matching restore records", value: snapshot.apps.filter(\.isOverridden).count.formatted())
            Text("Restore records may predate app updates. They are not verified build SDKs.")
                .font(.caption).foregroundStyle(.secondary)
            LabeledContent("Recorded scans", value: workspace.statistics.snapshots.count.formatted())
            LabeledContent("Last scan") { Text(snapshot.date, format: .dateTime.month().day().hour().minute()) }
        }
    }
    @ViewBuilder private func distribution(_ snapshot: SDKSnapshot) -> some View {
        let buckets = snapshot.distribution(metric: metric, grouping: grouping)
        if !buckets.isEmpty {
            Chart(buckets) { bucket in
                BarMark(x: .value(ShiftLanguage.text("Apps"), bucket.count),
                        y: .value("SDK", sdkLabel(bucket.sdk, grouping: grouping)))
                    .foregroundStyle(bucket.sdk == nil ? Color.gray : .teal)
                    .cornerRadius(3)
            }
            .chartYAxis {
                AxisMarks(preset: .aligned, position: .leading) { AxisValueLabel() }
            }
            .frame(height: CGFloat(max(1, buckets.count)) * 30 + 24)
            // The equivalent navigable table below is clearer with VoiceOver.
            .accessibilityHidden(true)
            HStack {
                Text("SDK"); Spacer(); Text("Apps"); Text("Share").frame(minWidth: 60, alignment: .trailing)
            }.font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(buckets) { bucket in
                NavigationLink {
                    StatisticsAppsScreen(apps: snapshot.apps(in: bucket, metric: metric, grouping: grouping),
                                         title: sdkLabel(bucket.sdk, grouping: grouping))
                } label: {
                    HStack {
                        Text(sdkLabel(bucket.sdk, grouping: grouping)).font(.body.monospacedDigit())
                        Spacer()
                        Text(bucket.count, format: .number).monospacedDigit()
                        Text(bucket.percentage / 100, format: .percent.precision(.fractionLength(1)))
                            .monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 60, alignment: .trailing)
                    }
                }.accessibilityElement(children: .combine)
            }
        }
        Text("Percentages include every observed app, including Unknown.")
            .font(.caption).foregroundStyle(.secondary)
    }
    private var trends: some View {
        Section("Trends") {
            Picker("Time range", selection: $range) {
                ForEach(StatisticsRange.allCases, id: \.self) { Text(LocalizedStringKey($0.title)).tag($0) }
            }.pickerStyle(.segmented)
            if snapshots.isEmpty {
                Text("No observations in this period.").foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(chartSnapshots) { snapshot in
                        ForEach(snapshot.distribution(metric: metric, grouping: grouping)) { bucket in
                            PointMark(x: .value(ShiftLanguage.text("Date"), snapshot.date),
                                      y: .value(ShiftLanguage.text("Share"), bucket.percentage))
                                .foregroundStyle(by: .value("SDK", sdkLabel(bucket.sdk, grouping: grouping)))
                                .symbol(by: .value("SDK", sdkLabel(bucket.sdk, grouping: grouping)))
                        }
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxisLabel(ShiftLanguage.text("Share (%)"))
                .frame(height: 230).accessibilityHidden(true)
                Picker("SDK at least", selection: $threshold) {
                    ForEach(thresholds, id: \.description) { Text($0.description).tag($0.description) }
                }
                if let tag = ReleaseTag.parse(threshold) {
                    Chart(chartSnapshots) { snapshot in
                        LineMark(x: .value(ShiftLanguage.text("Date"), snapshot.date),
                                 y: .value(ShiftLanguage.text("Share"), thresholdPercentage(snapshot, threshold: tag)))
                            .foregroundStyle(.teal)
                        PointMark(x: .value(ShiftLanguage.text("Date"), snapshot.date),
                                  y: .value(ShiftLanguage.text("Share"), thresholdPercentage(snapshot, threshold: tag)))
                            .foregroundStyle(.teal)
                    }
                    .chartYScale(domain: 0...100).chartYAxisLabel(ShiftLanguage.text("Share (%)"))
                    .frame(height: 170).accessibilityHidden(true)
                }
                NavigationLink("Observation table") {
                    List(snapshots.reversed()) { snapshot in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(snapshot.date, format: .dateTime.year().month().day().hour().minute()).font(.headline)
                            Text(LocalizedStringKey(reasonLabel(snapshot.reason))).font(.caption).foregroundStyle(.secondary)
                            ForEach(snapshot.distribution(metric: metric, grouping: grouping)) { bucket in
                                HStack {
                                    Text(sdkLabel(bucket.sdk, grouping: grouping)); Spacer()
                                    Text(bucket.count, format: .number)
                                    Text(bucket.percentage / 100, format: .percent.precision(.fractionLength(1)))
                                }.font(.subheadline.monospacedDigit()).accessibilityElement(children: .combine)
                            }
                            ForEach(snapshot.supportDistribution(metric: metric)) { bucket in
                                LabeledContent {
                                    Text(bucket.count.formatted() + " · " + (bucket.percentage / 100).formatted(.percent.precision(.fractionLength(1))))
                                } label: { Text(LocalizedStringKey(supportLabel(bucket.group))) }
                            }
                            if let tag = ReleaseTag.parse(threshold) {
                                LabeledContent("SDK at least") {
                                    Text(tag.description + " · " + (thresholdPercentage(snapshot, threshold: tag) / 100).formatted(.percent.precision(.fractionLength(1))))
                                }.font(.subheadline.monospacedDigit())
                            }
                        }.padding(.vertical, 4)
                    }.navigationTitle("Observation table")
                }
            }
            Text("Charts use the latest scan each day. Lines connect observations; days without scans have no recorded values. The table and exports include every scan.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func thresholdPercentage(_ snapshot: SDKSnapshot, threshold: ReleaseTag) -> Double {
        guard !snapshot.apps.isEmpty else { return 0 }
        let count = snapshot.apps.filter { app in
            guard let sdk = metric == .current ? app.currentSDK : app.buildSDK else { return false }
            return sdk >= threshold
        }.count
        return Double(count) * 100 / Double(snapshot.apps.count)
    }
    private var changes: some View {
        Section("Changes in this period") {
            if let first = snapshots.first, let last = snapshots.last, first.id != last.id {
                let before = Dictionary(uniqueKeysWithValues: first.apps.map { ($0.id, $0) })
                let after = Dictionary(uniqueKeysWithValues: last.apps.map { ($0.id, $0) })
                let matched = Set(before.keys).intersection(after.keys)
                let tagChanges = matched.filter { before[$0]?.currentSDK != after[$0]?.currentSDK }.count
                let buildChanges = matched.filter { before[$0]?.buildSDK != nil && after[$0]?.buildSDK != nil && before[$0]?.buildSDK != after[$0]?.buildSDK }.count
                LabeledContent("Apps observed in both scans", value: matched.count.formatted())
                LabeledContent("Current tag changed", value: tagChanges.formatted())
                LabeledContent("Verified build SDK changed", value: buildChanges.formatted())
                LabeledContent("Newly observed", value: Set(after.keys).subtracting(before.keys).count.formatted())
                LabeledContent("No longer observed", value: Set(before.keys).subtracting(after.keys).count.formatted())
                Text("Compares the first and last scans in this period. Missing apps may be outside scan coverage. Tag changes may come from SDKShift or other tools.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Record another scan to compare changes over time.").foregroundStyle(.secondary)
            }
        }
    }
    private var exports: some View {
        Section("Export statistics") {
            Text("Exports include all recorded scans. Summary files contain counts only. App details include names, identifiers, and build evidence.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Include app details in JSON", isOn: $includeAppDetails)
            Button("Export summary CSV", systemImage: "tablecells") { prepareExport(format: .commaSeparatedText, detailed: false) }
            Button("Export 27.1 groups CSV", systemImage: "chart.bar.xaxis") { prepareExport(format: .commaSeparatedText, detailed: false, support: true) }
            Button("Export app details CSV", systemImage: "list.bullet.rectangle") { prepareExport(format: .commaSeparatedText, detailed: true) }
            Button("Export JSON archive", systemImage: "square.and.arrow.up") { prepareExport(format: .json, detailed: includeAppDetails) }
            if preparingExport { ProgressView() }
        }.disabled(preparingExport)
    }
    private func prepareExport(format: UTType, detailed: Bool, support: Bool = false) {
        let observations = workspace.statistics.snapshots
        let metric = metric, grouping = grouping
        preparingExport = true
        Task {
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    if format == .json { return try SDKStatisticsExport.json(observations, includeAppDetails: detailed) }
                    if support { return SDKStatisticsExport.supportCSV(observations, metric: metric) }
                    return detailed ? SDKStatisticsExport.observationsCSV(observations) : SDKStatisticsExport.summaryCSV(observations, metric: metric, grouping: grouping)
                }.value
                document = StatisticsDocument(data: data)
                exportType = format
                exportName = support ? "SDKShift-27.1-groups" : (detailed ? "SDKShift-app-history" : "SDKShift-summary")
                preparingExport = false; exporting = true
            } catch {
                preparingExport = false
                workspace.notice = "The statistics export could not be prepared."
            }
        }
    }
}

private func reasonLabel(_ reason: SDKScanReason) -> String {
    switch reason {
    case .launch: "App opened"
    case .foreground: "Returned to app"
    case .manual: "Manual scan"
    case .applied: "SDKShift applied changes"
    case .restored: "SDKShift restored values"
    case .operationRecovery: "Scan after incomplete operation"
    case .background: "Background scan"
    }
}

private func supportLabel(_ group: SDKSupportGroup) -> String {
    switch group {
    case .older: "SDK 27.0 and older"
    case .ready: "SDK 27.1 and newer"
    case .unknown: "Unknown"
    }
}
private func supportColor(_ group: SDKSupportGroup) -> Color {
    switch group { case .older: .orange; case .ready: .cyan; case .unknown: .gray }
}
private func supportLegend(_ group: SDKSupportGroup) -> String {
    switch group { case .older: "Below 27.1"; case .ready: "27.1+"; case .unknown: "Unknown" }
}

private struct SDKSupportTrendChart: View {
    let segments: [SDKSupportTrendSegment]
    let metric: SDKMetric
    @State private var selectedDate: Date?

    private var points: [SDKSupportTrendPoint] { segments.flatMap(\.points) }
    private var axisDates: [Date] {
        let dates = points.map(\.day)
        guard dates.count > 4 else { return dates }
        return [dates[0], dates[(dates.count - 1) / 3], dates[2 * (dates.count - 1) / 3], dates[dates.count - 1]]
    }
    private var inspected: SDKSupportTrendPoint? {
        guard let selectedDate else { return points.last }
        return SDKSupportHistory.nearestPoint(to: selectedDate, in: segments)
    }
    private var domain: ClosedRange<Date> {
        let first = points.first?.day ?? Date()
        let last = points.last?.day ?? first
        if points.count > 1 { return first...last }
        // A lone observation is displayed as one day's composition, without inventing a second scan.
        return first.addingTimeInterval(-21_600)...last.addingTimeInterval(21_600)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(segments) { segment in
                    ForEach(segment.points) { point in
                        if segment.points.count == 1 {
                            singleDay(point)
                        } else {
                            bands(point, segment: segment.id)
                        }
                        LineMark(x: .value(ShiftLanguage.text("Date"), point.day),
                                 y: .value(ShiftLanguage.text("Share"), point.older),
                                 series: .value("Boundary", segment.id.uuidString))
                            .foregroundStyle(Color.primary.opacity(0.8))
                            .lineStyle(StrokeStyle(lineWidth: 1.5))
                            .interpolationMethod(.linear)
                        if points.count <= 90 {
                            PointMark(x: .value(ShiftLanguage.text("Date"), point.day),
                                      y: .value(ShiftLanguage.text("Share"), point.older))
                                .foregroundStyle(Color.primary).symbolSize(16)
                        }
                    }
                }
                if selectedDate != nil, let inspected {
                    RuleMark(x: .value(ShiftLanguage.text("Date"), inspected.day))
                        .foregroundStyle(Color.primary.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    PointMark(x: .value(ShiftLanguage.text("Date"), inspected.day),
                              y: .value(ShiftLanguage.text("Share"), inspected.older))
                        .foregroundStyle(Color.primary).symbolSize(60)
                }
            }
            .chartForegroundStyleScale(domain: SDKSupportGroup.allCases.map { ShiftLanguage.text(supportLegend($0)) },
                                       range: SDKSupportGroup.allCases.map { supportColor($0) })
            .chartXScale(domain: domain, range: .plotDimension(padding: 0))
            .chartXAxis {
                AxisMarks(values: axisDates) { _ in
                    AxisGridLine(); AxisTick()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .chartYScale(domain: 0...100)
            .chartYAxis { AxisMarks(values: [0, 25, 50, 75, 100]) }
            .chartYAxisLabel(ShiftLanguage.text("Share (%)"))
            .chartXSelection(value: $selectedDate)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { inspect($0.location, proxy: proxy, geometry: geometry) }
                            .onEnded { inspect($0.location, proxy: proxy, geometry: geometry) })
                        .onContinuousHover { phase in
                            if case let .active(location) = phase, let frame = proxy.plotFrame {
                                guard geometry[frame].contains(location) else { return }
                                inspect(location, proxy: proxy, geometry: geometry)
                            }
                        }
                }
            }
            .frame(height: 230)
            .accessibilityLabel(Text("SDK 27.1 adoption"))
            .accessibilityValue(Text(inspected?.snapshot.date.formatted(date: .abbreviated, time: .shortened) ?? ""))
            .accessibilityAdjustableAction { direction in
                guard let inspected, let index = points.firstIndex(where: { $0.id == inspected.id }) else { return }
                switch direction {
                case .increment: selectedDate = points[min(index + 1, points.count - 1)].day
                case .decrement: selectedDate = points[max(index - 1, 0)].day
                @unknown default: break
                }
            }
            if let inspected {
                VStack(alignment: .leading, spacing: 8) {
                    Text(inspected.snapshot.date, format: .dateTime.year().month().day().hour().minute())
                        .font(.caption.weight(.semibold))
                    ForEach(inspected.snapshot.supportDistribution(metric: metric)) { bucket in
                        HStack {
                            Label(LocalizedStringKey(supportLabel(bucket.group)), systemImage: "circle.fill")
                                .foregroundStyle(supportColor(bucket.group))
                            Spacer(minLength: 8)
                            Text("\(bucket.count) apps").monospacedDigit()
                            Text(bucket.percentage / 100, format: .percent.precision(.fractionLength(1)))
                                .monospacedDigit().frame(minWidth: 48, alignment: .trailing)
                        }.font(.caption).accessibilityElement(children: .combine)
                    }
                }
                .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }
            Text(LocalizedStringKey(points.count == 1
                 ? "Only one day recorded. More scans will build the trend."
                 : "Slide your finger or hover over the chart to inspect a recorded day. Counts and percentages use that day’s last scan."))
                .font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical, 6)
    }

    private func inspect(_ location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        guard let frame = proxy.plotFrame else { return }
        let plot = geometry[frame]
        let x = min(max(location.x - plot.minX, 0), plot.width)
        selectedDate = proxy.value(atX: x, as: Date.self)
    }

    @ChartContentBuilder private func bands(_ point: SDKSupportTrendPoint, segment: UUID) -> some ChartContent {
        AreaMark(x: .value("Date", point.day), yStart: .value("Share", 0), yEnd: .value("Share", point.older),
                 series: .value("Segment", segment.uuidString + "older"))
            .foregroundStyle(by: .value("SDK group", ShiftLanguage.text(supportLegend(.older))))
            .interpolationMethod(.linear)
        AreaMark(x: .value("Date", point.day), yStart: .value("Share", point.older), yEnd: .value("Share", point.readyUpperBound),
                 series: .value("Segment", segment.uuidString + "ready"))
            .foregroundStyle(by: .value("SDK group", ShiftLanguage.text(supportLegend(.ready))))
            .interpolationMethod(.linear)
        AreaMark(x: .value("Date", point.day), yStart: .value("Share", point.readyUpperBound), yEnd: .value("Share", 100),
                 series: .value("Segment", segment.uuidString + "unknown"))
            .foregroundStyle(by: .value("SDK group", ShiftLanguage.text(supportLegend(.unknown))))
            .interpolationMethod(.linear)
    }

    @ChartContentBuilder private func singleDay(_ point: SDKSupportTrendPoint) -> some ChartContent {
        ForEach(SDKSupportGroup.allCases, id: \.self) { group in
            RectangleMark(xStart: .value("Date", point.day.addingTimeInterval(-21_600)),
                          xEnd: .value("Date", point.day.addingTimeInterval(21_600)),
                          yStart: .value("Share", group == .older ? 0 : (group == .ready ? point.older : point.readyUpperBound)),
                          yEnd: .value("Share", group == .older ? point.older : (group == .ready ? point.readyUpperBound : 100)))
                .foregroundStyle(by: .value("SDK group", ShiftLanguage.text(supportLegend(group))))
        }
    }
}

private enum SDKThresholdFilter: String, CaseIterable {
    case all, reached, dropped
    var title: String {
        switch self { case .all: "All changes"; case .reached: "Reached 27.1"; case .dropped: "Dropped below 27.1" }
    }
}

private struct SDKThresholdChangelogScreen: View {
    @Environment(ShiftWorkspace.self) private var workspace
    let changes: [SDKThresholdChange]
    let metric: SDKMetric
    @State private var filter = SDKThresholdFilter.all
    @State private var exporting = false
    @State private var document: StatisticsDocument?
    @State private var preparingExport = false

    private var filtered: [SDKThresholdChange] {
        changes.filter { filter == .all || $0.direction.rawValue == filter.rawValue }
    }
    private var days: [Date] {
        Set(filtered.map { Calendar.current.startOfDay(for: $0.date) }).sorted(by: >)
    }
    var body: some View {
        List {
            Section {
                Text(LocalizedStringKey(metric == .current ? "Current tags include SDKShift overrides and changes made by other tools."
                     : "Build SDKs are read from accessible executable headers. Unreadable or unsupported bundles remain Unknown."))
                    .font(.caption).foregroundStyle(.secondary)
                Picker("SDK 27.1 changelog", selection: $filter) {
                    ForEach(SDKThresholdFilter.allCases, id: \.self) { Text(LocalizedStringKey($0.title)).tag($0) }
                }.pickerStyle(.segmented)
                Text("Crossings are detected between consecutive scans; dates are observation times, not exact update times.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if filtered.isEmpty {
                ContentUnavailableView("No threshold crossings", systemImage: "arrow.up.arrow.down",
                    description: Text("No observed apps crossed 27.1 for this measure and period."))
            }
            ForEach(days, id: \.self) { day in
                Section {
                    ForEach(filtered.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }) { change in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(verbatim: change.after.title).font(.headline)
                                Spacer()
                                Image(systemName: change.direction == .reached ? "arrow.up.right" : "arrow.down.right")
                                    .foregroundStyle(change.direction == .reached ? Color.cyan : Color.orange)
                            }
                            Text(LocalizedStringKey(change.direction == .reached ? "Reached 27.1" : "Dropped below 27.1"))
                                .font(.caption.weight(.semibold))
                            LabeledContent(LocalizedStringKey(metric == .current ? "Current tag" : "Build SDK"),
                                           value: change.previousSDK.description + " → " + change.sdk.description)
                                .font(.subheadline.monospacedDigit())
                            if change.before.appVersion != nil || change.after.appVersion != nil {
                                LabeledContent("App version", value: (change.before.appVersion ?? "—") + " → " + (change.after.appVersion ?? "—"))
                                    .font(.caption)
                            }
                            if change.before.appBuild != nil || change.after.appBuild != nil {
                                LabeledContent("App build", value: (change.before.appBuild ?? "—") + " → " + (change.after.appBuild ?? "—"))
                                    .font(.caption)
                            }
                            Text(verbatim: change.after.id).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                            Text(verbatim: change.previousDate.formatted(.dateTime.month().day().hour().minute())
                                 + " → " + change.date.formatted(.dateTime.month().day().hour().minute()))
                                .font(.caption)
                            Text(LocalizedStringKey(reasonLabel(change.reason))).font(.caption2).foregroundStyle(.secondary)
                            if change.hasOverrideEvidence {
                                Label("Matching SDKShift restore record", systemImage: "checkmark.seal")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 5)
                    }
                } header: { Text(day, format: .dateTime.year().month().day()) }
            }
            Section {
                Button("Export changelog CSV", systemImage: "square.and.arrow.up") {
                    let records = filtered
                    preparingExport = true
                    Task {
                        let data = await Task.detached(priority: .userInitiated) {
                            SDKStatisticsExport.thresholdChangesCSV(records)
                        }.value
                        document = StatisticsDocument(data: data)
                        preparingExport = false
                        exporting = true
                    }
                }.disabled(preparingExport)
                if preparingExport { ProgressView() }
                Text("Changelog exports app names, identifiers, and both SDK versions for the selected measure and period.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("SDK 27.1 changelog")
        .fileExporter(isPresented: $exporting, document: document, contentType: .commaSeparatedText,
                      defaultFilename: "SDKShift-27.1-changelog-" + metric.rawValue) { result in
            if case .failure = result { workspace.notice = "The statistics export could not be saved. Try another location." }
            document = nil
        }
    }
}

private struct StatisticsAppsScreen: View {
    let apps: [SDKAppObservation]
    let title: String
    var body: some View {
        List(apps.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { app in
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: app.title).font(.headline)
                Text(verbatim: app.id).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                LabeledContent("Current tag", value: app.currentSDK.description)
                LabeledContent("Build SDK", value: app.buildSDK?.description ?? ShiftLanguage.text("Unknown"))
                if let version = app.appVersion { LabeledContent("App version", value: version) }
                if let build = app.appBuild { LabeledContent("App build", value: build) }
                if app.isOverridden { Label("Matching SDKShift restore record", systemImage: "checkmark.seal").foregroundStyle(.teal) }
                if let original = app.recordedOriginal {
                    LabeledContent("Recorded original tag", value: original.description)
                    Text("Restore records may predate app updates. They are not verified build SDKs.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }.font(.subheadline).padding(.vertical, 4)
        }.navigationTitle(title)
    }
}

private struct StatisticsDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .json] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
