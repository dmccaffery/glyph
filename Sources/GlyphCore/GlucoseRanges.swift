// Copyright 2026 BitWise Media Group Ltd
// SPDX-License-Identifier: MIT

import Foundation

/// The lowest and highest reading in one slice of time: one bar of the
/// History chart.
public struct GlucoseRangeBucket: Sendable, Hashable, Identifiable {
    /// Where the bar sits relative to the target range.
    public enum Excursion: Sendable, Hashable {
        /// The lowest reading was below the target range.
        case below
        /// Every reading was in range.
        case within
        /// The highest reading was above the target range (and none was below).
        case above
    }

    public let start: Date
    public let end: Date
    public let low: Double
    public let high: Double
    public let count: Int

    public var id: Date { start }

    public init(start: Date, end: Date, low: Double, high: Double, count: Int) {
        self.start = start
        self.end = end
        self.low = low
        self.high = high
        self.count = count
    }

    /// A low counts before a high: it is the more urgent of the two.
    public func excursion(from target: TargetRange) -> Excursion {
        if low < target.lower { return .below }
        if high > target.upper { return .above }
        return .within
    }

    public func contains(_ date: Date) -> Bool { start <= date && date < end }
}

public enum GlucoseRanges {
    /// Groups readings into back-to-back slices `minutes` long, aligned to the
    /// local clock (hourly bars run 16:00–17:00 in any time zone), and returns
    /// each non-empty slice's low and high, oldest first. `minutes` should
    /// divide a day.
    public static func bucket(
        _ readings: some Sequence<(date: Date, mgdL: Double)>,
        minutes: Int,
        timeZone: TimeZone = .current
    ) -> [GlucoseRangeBucket] {
        precondition(minutes > 0, "A bucket needs a width")
        let width = Double(minutes) * 60
        var slices: [Int: (offset: Double, low: Double, high: Double, count: Int)] = [:]
        for reading in readings {
            let offset = Double(timeZone.secondsFromGMT(for: reading.date))
            let key = Int(((reading.date.timeIntervalSince1970 + offset) / width).rounded(.down))
            if let slice = slices[key] {
                slices[key] = (
                    slice.offset, min(slice.low, reading.mgdL), max(slice.high, reading.mgdL), slice.count + 1
                )
            } else {
                slices[key] = (offset, reading.mgdL, reading.mgdL, 1)
            }
        }
        return slices.keys.sorted().map { key in
            let slice = slices[key]!
            let start = Date(timeIntervalSince1970: Double(key) * width - slice.offset)
            return GlucoseRangeBucket(
                start: start, end: start.addingTimeInterval(width), low: slice.low, high: slice.high,
                count: slice.count)
        }
    }

    /// The bar width for a visible window: about two dozen bars on screen,
    /// as the Health app shows a day as 24 hourly bars.
    public static func bucketMinutes(forWindowHours hours: Int) -> Int {
        switch hours {
        case ...3: 10
        case ...6: 15
        case ...12: 30
        default: 60
        }
    }
}
