//
//  PlayEventMerger.swift
//  MusicShuffleCore
//

import Foundation

/// Joins the plays of several devices without counting a play two times.
///
/// The iPhone and the Mac can both see one play. The Mac sees it when it happens. The iPhone sees it
/// later, because the Music library syncs play counts between devices. So each device can have an
/// event for the same play.
///
/// The merger finds events of one song, from different devices, that cover the same time. It keeps the
/// events of the one device that saw the most plays in that time, and drops the events of the others.
/// When devices see the same number of plays, it prefers the device with the more exact dates.
///
/// A limit: if two devices play the same song at nearly the same time, and the library does not sync
/// play counts, the merger counts those plays one time.
public enum PlayEventMerger {
    /// An exact play can differ in time between devices, because one device notes the start of the song
    /// and the other notes the date from the library.
    static let exactTolerance: TimeInterval = 10 * 60
    /// The time that covers an estimated play that has no window (from before sync existed).
    static let unknownWindow: TimeInterval = 12 * 60 * 60

    public static func merge(_ events: [PlayEvent]) -> [PlayEvent] {
        let dated = events.filter { $0.kind != .baseline }
        // With one device, there is nothing to merge.
        guard Set(dated.map(\.deviceID)).count > 1 else { return events }

        var result = events.filter { $0.kind == .baseline }
        for songEvents in Dictionary(grouping: dated, by: \.songKey).values {
            result += mergeSong(songEvents)
        }
        return result.sorted { $0.date < $1.date }
    }

    private static func interval(of event: PlayEvent) -> ClosedRange<Date> {
        switch event.kind {
        case .exact, .baseline:
            return event.date.addingTimeInterval(-exactTolerance)...event.date.addingTimeInterval(exactTolerance)
        case .estimated:
            if let start = event.windowStart, let end = event.windowEnd {
                return start...max(start, end)
            }
            return event.date.addingTimeInterval(-unknownWindow)...event.date.addingTimeInterval(unknownWindow)
        }
    }

    private static func mergeSong(_ events: [PlayEvent]) -> [PlayEvent] {
        let sorted = events.map { (event: $0, interval: interval(of: $0)) }
            .sorted { $0.interval.lowerBound < $1.interval.lowerBound }

        // A cluster is a run of events whose times overlap.
        var clusters: [[PlayEvent]] = []
        var clusterEnd = Date.distantPast
        for item in sorted {
            if item.interval.lowerBound <= clusterEnd, !clusters.isEmpty {
                clusters[clusters.count - 1].append(item.event)
                clusterEnd = max(clusterEnd, item.interval.upperBound)
            } else {
                clusters.append([item.event])
                clusterEnd = item.interval.upperBound
            }
        }
        return clusters.flatMap(bestDevice)
    }

    private static func bestDevice(in cluster: [PlayEvent]) -> [PlayEvent] {
        let byDevice = Dictionary(grouping: cluster, by: \.deviceID)
        guard byDevice.count > 1 else { return cluster }
        let best = byDevice.max { first, second in
            let a = score(first.key, first.value), b = score(second.key, second.value)
            return a.plays != b.plays ? a.plays < b.plays
                : a.exact != b.exact ? a.exact < b.exact
                : first.key > second.key
        }
        return best?.value ?? cluster
    }

    private static func score(_ device: String, _ events: [PlayEvent]) -> (plays: Int, exact: Int) {
        (events.reduce(0) { $0 + $1.count }, events.filter { $0.kind == .exact }.count)
    }
}
