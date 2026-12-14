//
//  PlayStatistics.swift
//  MusicShuffleCore
//

import Foundation

/// A song, artist or album with its play totals.
public struct RankedItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let plays: Int
    public let listeningTime: TimeInterval
}

public struct TimelineBucket: Identifiable, Hashable, Sendable {
    public var id: Date { start }
    public let start: Date
    public let plays: Int
}

/// Play totals and top lists for one time range.
public struct PlayStatistics: Equatable, Sendable {
    public let range: StatsRange
    public let totalPlays: Int
    /// The plays that have an estimated date.
    public let estimatedPlays: Int
    public let listeningTime: TimeInterval
    public let topSongs: [RankedItem]
    public let topArtists: [RankedItem]
    public let topAlbums: [RankedItem]
    /// Plays per `timelineComponent`. Baseline plays have no real date, so they are not in the timeline.
    public let timeline: [TimelineBucket]
    public let timelineComponent: Calendar.Component

    /// - Parameter limit: The maximum number of items in each top list.
    public init(events: [PlayEvent], range: StatsRange, calendar: Calendar = .current, limit: Int = 25) {
        let events = events.filter { range.interval == nil || ($0.kind != .baseline && range.contains($0.date)) }
        let datedEvents = events.filter { $0.kind != .baseline }

        self.range = range
        totalPlays = events.reduce(0) { $0 + $1.count }
        estimatedPlays = events.filter { $0.kind == .estimated }.reduce(0) { $0 + $1.count }
        listeningTime = events.reduce(0) { $0 + $1.listeningTime }

        topSongs = Self.rank(events, limit: limit) {
            // The key does not use the song ID, because the iPhone and the Mac give different IDs to a song.
            ($0.songKey, $0.title, "\($0.artist) · \($0.albumTitle)")
        }
        let albums = Self.albumPlays(events)
        topAlbums = Self.rankAlbums(albums, limit: limit)
        topArtists = Self.rankArtists(albums, limit: limit)

        let component = Self.timelineComponent(for: range, events: datedEvents)
        timelineComponent = component
        var buckets: [Date: Int] = [:]
        for event in datedEvents {
            let start = calendar.dateInterval(of: component, for: event.date)?.start ?? event.date
            buckets[start, default: 0] += event.count
        }
        timeline = buckets.map { TimelineBucket(start: $0.key, plays: $0.value) }.sorted { $0.start < $1.start }
    }

    private static func rank(_ events: [PlayEvent],
                             limit: Int,
                             by describe: (PlayEvent) -> (key: String, title: String, subtitle: String?)) -> [RankedItem] {
        var totals: [String: (title: String, subtitle: String?, plays: Int, time: TimeInterval)] = [:]
        for event in events {
            let (key, title, subtitle) = describe(event)
            var total = totals[key] ?? (title, subtitle, 0, 0)
            total.plays += event.count
            total.time += event.listeningTime
            totals[key] = total
        }
        let items = totals.map {
            RankedItem(id: $0.key, title: $0.value.title, subtitle: $0.value.subtitle,
                       plays: $0.value.plays, listeningTime: $0.value.time)
        }
        return sorted(items, limit: limit)
    }

    private static func sorted(_ items: [RankedItem], limit: Int) -> [RankedItem] {
        Array(items.sorted {
            if $0.plays != $1.plays { return $0.plays > $1.plays }
            if $0.listeningTime != $1.listeningTime { return $0.listeningTime > $1.listeningTime }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }.prefix(limit))
    }

    /// The full plays of one album by one artist.
    private struct AlbumPlays {
        let artist: String
        let albumTitle: String
        let albumArtist: String
        let fullPlays: Int
        let listeningTime: TimeInterval
    }

    /// An album play is one play of every track of the album. The track plays are added up,
    /// and the sum is divided by the number of tracks. A part of an album play does not count.
    private static func albumPlays(_ events: [PlayEvent]) -> [AlbumPlays] {
        struct Total {
            var title: String
            var albumArtist: String
            var artist: String
            var plays = 0
            var time: TimeInterval = 0
            var trackCount = 0
            var songs: Set<String> = []
        }
        var totals: [String: Total] = [:]
        for event in events {
            let key = "\(event.albumArtist)\u{1F}\(event.albumTitle)\u{1F}\(event.artist)"
            var total = totals[key] ?? Total(title: event.albumTitle, albumArtist: event.albumArtist, artist: event.artist)
            total.plays += event.count
            total.time += event.listeningTime
            total.trackCount = max(total.trackCount, event.albumTrackCount)
            total.songs.insert(event.songKey)
            totals[key] = total
        }
        return totals.values.map { total in
            // An old play has no track count. The number of different songs played is the best guess.
            let tracks = max(total.trackCount, total.songs.count, 1)
            return AlbumPlays(artist: total.artist, albumTitle: total.title, albumArtist: total.albumArtist,
                              fullPlays: total.plays / tracks, listeningTime: total.time)
        }
    }

    private static func rankAlbums(_ albums: [AlbumPlays], limit: Int) -> [RankedItem] {
        var merged: [String: RankedItem] = [:]
        for album in albums {
            let key = "\(album.albumArtist)\u{1F}\(album.albumTitle)"
            let old = merged[key]
            merged[key] = RankedItem(id: key, title: album.albumTitle, subtitle: album.albumArtist,
                                     plays: (old?.plays ?? 0) + album.fullPlays,
                                     listeningTime: (old?.listeningTime ?? 0) + album.listeningTime)
        }
        return sorted(Array(merged.values), limit: limit)
    }

    private static func rankArtists(_ albums: [AlbumPlays], limit: Int) -> [RankedItem] {
        var merged: [String: RankedItem] = [:]
        for album in albums {
            let old = merged[album.artist]
            merged[album.artist] = RankedItem(id: album.artist, title: album.artist, subtitle: nil,
                                              plays: (old?.plays ?? 0) + album.fullPlays,
                                              listeningTime: (old?.listeningTime ?? 0) + album.listeningTime)
        }
        return sorted(Array(merged.values), limit: limit)
    }

    static func timelineComponent(for range: StatsRange, events: [PlayEvent]) -> Calendar.Component {
        switch range.unit {
        case .day: return .hour
        case .week, .month: return .day
        case .year: return .month
        case .allTime, .custom:
            let span: TimeInterval
            if let interval = range.interval {
                span = interval.duration
            } else if let first = events.map(\.date).min(), let last = events.map(\.date).max() {
                span = last.timeIntervalSince(first)
            } else {
                span = 0
            }
            let day: TimeInterval = 24 * 60 * 60
            switch span {
            case ...(2 * day): return .hour
            case ...(62 * day): return .day
            case ...(3 * 366 * day): return .month
            default: return .year
            }
        }
    }
}
