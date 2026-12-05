// Copyright 2026 BitWise Media Group Ltd
// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import GlyphCore

struct GlucoseRangesTests {
    /// 2026-12-04 16:00:00 UTC.
    static let fourPM = Date(timeIntervalSince1970: 1_796_400_000)
    static let utc = TimeZone(identifier: "UTC")!

    @Test func emptyHasNoBuckets() {
        #expect(GlucoseRanges.bucket([], minutes: 60, timeZone: Self.utc).isEmpty)
    }

    @Test func lowAndHighPerSliceOldestFirst() throws {
        let readings: [(date: Date, mgdL: Double)] = [
            (Self.fourPM.addingTimeInterval(65 * 60), 200),  // 17:05
            (Self.fourPM, 120),  // 16:00
            (Self.fourPM.addingTimeInterval(30 * 60), 90),  // 16:30
            (Self.fourPM.addingTimeInterval(59 * 60), 140),  // 16:59
        ]
        let buckets = GlucoseRanges.bucket(readings, minutes: 60, timeZone: Self.utc)
        #expect(buckets.count == 2)
        let first = try #require(buckets.first)
        #expect(first.start == Self.fourPM)
        #expect(first.end == Self.fourPM.addingTimeInterval(3600))
        #expect(first.low == 90)
        #expect(first.high == 140)
        #expect(first.count == 3)
        let second = try #require(buckets.last)
        #expect(second.start == Self.fourPM.addingTimeInterval(3600))
        #expect(second.low == 200)
        #expect(second.high == 200)
        #expect(second.count == 1)
    }

    @Test func slicesAlignToTheLocalClock() throws {
        // India is UTC+5:30, so 16:00 UTC is 21:30 local: an hourly slice
        // starts half an hour before it, at 21:00 local.
        let india = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let buckets = GlucoseRanges.bucket([(Self.fourPM, 100)], minutes: 60, timeZone: india)
        let bucket = try #require(buckets.first)
        #expect(bucket.start == Self.fourPM.addingTimeInterval(-30 * 60))
        #expect(bucket.contains(Self.fourPM))
        #expect(!bucket.contains(bucket.end))
    }

    @Test func excursionPrefersLows() {
        let target = TargetRange.standard
        func bucket(_ low: Double, _ high: Double) -> GlucoseRangeBucket {
            GlucoseRangeBucket(start: Self.fourPM, end: Self.fourPM, low: low, high: high, count: 2)
        }
        #expect(bucket(70, 180).excursion(from: target) == .within)
        #expect(bucket(69, 120).excursion(from: target) == .below)
        #expect(bucket(100, 181).excursion(from: target) == .above)
        #expect(bucket(60, 250).excursion(from: target) == .below)
    }

    @Test func aboutTwoDozenBarsPerWindow() {
        for hours in [3, 6, 12, 24] {
            let bars = hours * 60 / GlucoseRanges.bucketMinutes(forWindowHours: hours)
            #expect((18...24).contains(bars))
            #expect(1440 % GlucoseRanges.bucketMinutes(forWindowHours: hours) == 0)
        }
    }
}
