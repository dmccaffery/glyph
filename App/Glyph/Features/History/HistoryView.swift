// Copyright 2026 BitWise Media Group Ltd
// SPDX-License-Identifier: MIT

import GlyphCore
import SwiftData
import SwiftUI

/// Fourteen days of readings.
///
/// Primary pane: a horizontally scrollable range chart, one bar per slice of
/// a 3/6/12/24-hour window, with a scrub callout. Secondary pane: 14-day
/// statistics and the ambulatory glucose profile.
///
/// Everything derived from the readings is worked out once per new reading,
/// not on each render, and the scroll position never re-renders the view,
/// so the chart scrolls smoothly over a fortnight.
struct HistoryView: View {
    static let days = 14
    static let windows = [3, 6, 12, 24]

    @Environment(AppSettings.self) private var settings
    @Query private var readings: [GlucoseReading]
    @SceneStorage("history.hours") private var hours = 6
    /// Held here, above the panes, so folding or unfolding keeps the scroll
    /// position and scrub; not in scene storage, so the app always opens on
    /// the latest readings.
    @State private var chart = HistoryChartState()
    @State private var series: [(date: Date, mgdL: Double)] = []
    @State private var profile: [AGPBucket] = []
    @State private var buckets: [GlucoseRangeBucket] = []

    init() {
        let since = Date.now.addingTimeInterval(-Double(Self.days) * 86_400)
        _readings = Query(filter: #Predicate<GlucoseReading> { $0.date >= since }, sort: \.date)
    }

    var body: some View {
        NavigationStack {
            SectionPanes {
                Picker("Window", selection: $hours) {
                    ForEach(Self.windows, id: \.self) { Text("\($0) h").tag($0) }
                }
                .pickerStyle(.segmented)

                Card {
                    HistoryChart(
                        state: chart, buckets: buckets, hours: hours, unit: settings.unit, target: settings.target,
                        lowThreshold: settings.alerts.low.isEnabled ? settings.alerts.low.threshold : nil,
                        highThreshold: settings.alerts.high.isEnabled ? settings.alerts.high.threshold : nil
                    )
                    .expandingHeight(aspectRatio: 1.6)
                }
            } secondary: {
                StatisticsCard(series: series)
                Card(title: "Daily pattern (\(Self.days) days)") {
                    AGPChart(profile: profile)
                        .expandingHeight(aspectRatio: 2)
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: ReadingsVersion(count: readings.count, latest: readings.last?.date), initial: true) {
            series = readings.map { (date: $0.date, mgdL: $0.mgdL) }
            profile = AGPProfile.compute(series)
            rebucket()
        }
        .onChange(of: hours) { rebucket() }
    }

    private func rebucket() {
        buckets = GlucoseRanges.bucket(series, minutes: GlucoseRanges.bucketMinutes(forWindowHours: hours))
    }
}

/// Changes when a reading is added, back-filled or removed.
private struct ReadingsVersion: Equatable {
    var count: Int
    var latest: Date?
}

/// Where the History chart is scrolled to and what is scrubbed.
@Observable
final class HistoryChartState {
    /// The leading edge of the visible window, or nil to follow the latest
    /// reading. Ignored by observation: the chart writes it on every frame of
    /// a scroll, and nothing needs to re-render for that.
    @ObservationIgnored var anchor: Date?
    var selection: Date?
}

/// The range chart and its scrolling. Re-renders when the bars or the window
/// change, not while scrolling; scrubbing re-renders only the chart.
private struct HistoryChart: View {
    var state: HistoryChartState
    var buckets: [GlucoseRangeBucket]
    var hours: Int
    var unit: GlucoseUnit
    var target: TargetRange
    var lowThreshold: Double?
    var highThreshold: Double?

    var body: some View {
        @Bindable var state = state
        let domain = domain
        GlucoseRangeChart(
            buckets: buckets, unit: unit, target: target, lowThreshold: lowThreshold, highThreshold: highThreshold,
            domain: domain, selection: $state.selection
        )
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: window)
        .chartScrollPosition(x: scrollPosition(latest: domain.upperBound.addingTimeInterval(-window)))
    }

    private var window: TimeInterval { Double(hours) * 3600 }

    /// From the oldest bar (or a window before the newest) to the end of the
    /// newest bar.
    private var domain: ClosedRange<Date> {
        let end = buckets.last?.end ?? Date.now
        return min(buckets.first?.start ?? end, end.addingTimeInterval(-window))...end
    }

    /// Scrolled to the trailing edge, the chart follows new readings; scrolled
    /// back, it stays where it was put.
    private func scrollPosition(latest: Date) -> Binding<Date> {
        Binding {
            state.anchor ?? latest
        } set: { position in
            state.anchor = position.timeIntervalSince(latest) > -60 ? nil : position
        }
    }
}

/// Average, GMI, time in ranges and variability over the period.
struct StatisticsCard: View {
    @Environment(AppSettings.self) private var settings
    var series: [(date: Date, mgdL: Double)]

    var body: some View {
        Card(title: "Last \(HistoryView.days) days") {
            if let stats = GlucoseStatistics(mgdL: series.map(\.mgdL), target: settings.target) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        metric("Average", settings.unit.format(mgdL: stats.mean, withUnit: true))
                        metric("GMI", stats.gmi.formatted(.number.precision(.fractionLength(1))) + " %")
                    }
                    GridRow {
                        metric("Time in range", percent(stats.inRange))
                        metric(
                            "Variability (CV)",
                            stats.coefficientOfVariation.formatted(.number.precision(.fractionLength(0))) + " %")
                    }
                    GridRow {
                        metric("Below range", percent(stats.belowRange))
                        metric("Above range", percent(stats.aboveRange))
                    }
                }
                RangeBar(stats: stats)
                Text("\(stats.count) readings. GMI estimates HbA1c from the average; it is not a lab result.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("No readings in this period").foregroundStyle(.secondary)
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }
}
