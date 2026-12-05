// Copyright 2026 BitWise Media Group Ltd
// SPDX-License-Identifier: MIT

import Charts
import GlyphCore
import SwiftUI

/// The History chart: one bar per slice of time, from its lowest reading to
/// its highest, as the Health app draws glucose.
///
/// A bar is green when every reading in it was in range, red when one went
/// below and yellow when one went above. The target band and the alert
/// thresholds sit behind the bars. Scrubbing picks a bar and calls out its
/// range and times.
struct GlucoseRangeChart: View {
    var buckets: [GlucoseRangeBucket]
    var unit: GlucoseUnit
    var target: TargetRange
    var lowThreshold: Double?
    var highThreshold: Double?
    var domain: ClosedRange<Date>
    @Binding var selection: Date?

    var body: some View {
        let yDomain = yDomain
        let selected = selection.flatMap { date in buckets.first { $0.contains(date) } }
        Chart {
            RectangleMark(
                yStart: .value("Target low", unit.value(fromMgdL: target.lower)),
                yEnd: .value("Target high", unit.value(fromMgdL: target.upper))
            )
            .foregroundStyle(.green.opacity(0.12))

            if let lowThreshold {
                RuleMark(y: .value("Low alert", unit.value(fromMgdL: lowThreshold)))
                    .foregroundStyle(.red.opacity(0.7))
            }
            if let highThreshold {
                RuleMark(y: .value("High alert", unit.value(fromMgdL: highThreshold)))
                    .foregroundStyle(.yellow.opacity(0.8))
            }

            if let selected {
                RuleMark(x: .value("Selected", selected.start.addingTimeInterval(selected.duration / 2)))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        callout(for: selected)
                    }
            }

            ForEach(buckets) { bucket in
                let span = plottedSpan(bucket, in: yDomain)
                // A fifth of the slice either side leaves a gap between bars.
                RectangleMark(
                    xStart: .value("Start", bucket.start.addingTimeInterval(bucket.duration / 5)),
                    xEnd: .value("End", bucket.end.addingTimeInterval(-bucket.duration / 5)),
                    yStart: .value("Low", span.lowerBound),
                    yEnd: .value("High", span.upperBound)
                )
                .foregroundStyle(color(bucket).opacity(selected == nil || selected == bucket ? 1 : 0.4))
                .clipShape(.capsule)
                .accessibilityLabel(Text(bucket.start..<bucket.end, format: Self.intervalFormat))
                .accessibilityValue(rangeText(bucket))
            }
        }
        .chartYScale(domain: yDomain)
        .chartXScale(domain: domain)
        .chartXAxis {
            AxisMarks { _ in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(format: .dateTime.hour())
            }
        }
        .chartLegend(.hidden)
        .chartXSelection(value: $selection)
    }

    /// "4 Dec, 16:00–17:00".
    private static let intervalFormat = Date.IntervalFormatStyle().day().month(.abbreviated).hour().minute()

    /// 40 to at least 250 mg/dL (or 300 when values go higher), as the line
    /// chart does, so the band and thresholds stay in view.
    private var yDomain: ClosedRange<Double> {
        let highest = buckets.map(\.high).max() ?? 0
        let top = highest > 250 ? max(300, min(highest + 20, ReportingRange.highest)) : 250
        return unit.value(fromMgdL: ReportingRange.lowest)...unit.value(fromMgdL: top)
    }

    /// The bar's low and high in the display unit, inside the sensor's
    /// reporting range, and never shorter than a sliver of the axis so a
    /// slice with one reading still shows.
    private func plottedSpan(_ bucket: GlucoseRangeBucket, in yDomain: ClosedRange<Double>) -> ClosedRange<Double> {
        func plotted(_ mgdL: Double) -> Double {
            unit.value(fromMgdL: min(max(mgdL, ReportingRange.lowest), ReportingRange.highest))
        }
        let low = plotted(bucket.low)
        let high = plotted(bucket.high)
        let shortest = (yDomain.upperBound - yDomain.lowerBound) / 60
        guard high - low < shortest else { return low...high }
        let middle = (low + high) / 2
        return (middle - shortest / 2)...(middle + shortest / 2)
    }

    private func color(_ bucket: GlucoseRangeBucket) -> Color {
        switch bucket.excursion(from: target) {
        case .below: .red
        case .within: .green
        case .above: .yellow
        }
    }

    private func rangeText(_ bucket: GlucoseRangeBucket) -> String {
        let low = unit.format(mgdL: bucket.low)
        let high = unit.format(mgdL: bucket.high)
        return low == high ? "\(high) \(unit.symbol)" : "\(low)–\(high) \(unit.symbol)"
    }

    private func callout(for bucket: GlucoseRangeBucket) -> some View {
        VStack {
            Text(rangeText(bucket))
                .font(.headline.monospacedDigit())
            Text(bucket.start..<bucket.end, format: Self.intervalFormat)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.regularMaterial, in: .capsule)
    }
}

extension GlucoseRangeBucket {
    fileprivate var duration: TimeInterval { end.timeIntervalSince(start) }
}
