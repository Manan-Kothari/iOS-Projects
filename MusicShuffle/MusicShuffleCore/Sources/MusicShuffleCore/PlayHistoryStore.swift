//
//  PlayHistoryStore.swift
//  MusicShuffleCore
//

import Foundation
import SwiftData

@Model
final class PlayRecord {
    #Index<PlayRecord>([\.date])

    var songID: Int64
    var title: String
    var artist: String
    var albumArtist: String
    var albumTitle: String
    var date: Date
    var count: Int
    var duration: TimeInterval
    var kindRaw: String
    // The properties below came with sync. They have default values, so that SwiftData can
    // migrate a store that was made before. Rows from before sync have an empty device.
    var deviceID: String = ""
    var windowStart: Date?
    var recordName: String = ""
    /// `true` when the event is in iCloud. Events from other devices come from there.
    var isUploaded: Bool = false
    var albumTrackCount: Int = 0

    init(_ event: PlayEvent, isUploaded: Bool = false) {
        songID = Int64(bitPattern: event.songID)
        title = event.title
        artist = event.artist
        albumArtist = event.albumArtist
        albumTitle = event.albumTitle
        date = event.date
        count = event.count
        duration = event.duration
        kindRaw = event.kind.rawValue
        deviceID = event.deviceID
        windowStart = event.windowStart
        recordName = event.recordName
        self.isUploaded = isUploaded
        albumTrackCount = event.albumTrackCount
    }

    var event: PlayEvent {
        PlayEvent(songID: UInt64(bitPattern: songID),
                  title: title,
                  artist: artist,
                  albumArtist: albumArtist,
                  albumTitle: albumTitle,
                  date: date,
                  count: count,
                  duration: duration,
                  kind: PlayEvent.Kind(rawValue: kindRaw) ?? .estimated,
                  windowStart: windowStart,
                  deviceID: deviceID,
                  albumTrackCount: albumTrackCount)
    }
}

/// The play count of a song when it last changed.
@Model
final class SongSnapshot {
    #Unique<SongSnapshot>([\.songID])

    var songID: Int64
    var playCount: Int
    var checkedAt: Date

    init(songID: Int64, playCount: Int, checkedAt: Date) {
        self.songID = songID
        self.playCount = playCount
        self.checkedAt = checkedAt
    }
}

/// The date of the most recent full library check. There is one row at most.
@Model
final class LibraryCheck {
    var date: Date

    init(date: Date) {
        self.date = date
    }
}

/// Keeps the play history and the play count snapshots on disk.
///
/// The store is an actor with its own model context, so its work runs off the main thread.
/// Create it off the main thread too (for example in a detached task). A model context
/// that is made on the main thread can run its work on the main thread.
public actor PlayHistoryStore: ModelActor {
    public nonisolated let modelExecutor: any ModelExecutor
    public nonisolated let modelContainer: ModelContainer
    /// Names this device. New events get this name, and sync uses it to tell devices apart.
    public nonisolated let deviceID: String

    static let schema = Schema([PlayRecord.self, SongSnapshot.self, LibraryCheck.self])

    public static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration("PlayHistory", schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration("PlayHistory", schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }

    public init(modelContainer: ModelContainer, deviceID: String = "local") {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        modelExecutor = DefaultSerialModelExecutor(modelContext: context)
        self.modelContainer = modelContainer
        self.deviceID = deviceID
    }

    /// Compares the play counts of `songs` with the last check and saves the new plays.
    /// - Parameter isFullLibrary: `true` when `songs` is the whole library. The store then
    ///   records the check date once, instead of a new date for each song.
    /// - Returns: The new plays.
    @discardableResult
    public func reconcile(_ songs: [LibrarySong], isFullLibrary: Bool = false, now: Date = .now) throws -> [PlayEvent] {
        guard !songs.isEmpty else { return [] }
        let lastFullCheck = try fetchLastFullCheck()
        let existing = try snapshots(for: songs)
        // A song was last checked at its own snapshot date or at the last full check, whichever is later.
        let previous = existing.mapValues { record in
            PlayCountSnapshot(playCount: record.playCount,
                              checkedAt: max(record.checkedAt, lastFullCheck?.date ?? .distantPast))
        }
        let result = PlayCountReconciler.reconcile(songs: songs, previous: previous, now: now)

        // Stamp the new events with this device, so that sync can tell where they came from.
        let events = result.events.map { event -> PlayEvent in
            var event = event
            event.deviceID = deviceID
            return event
        }
        for event in events {
            modelContext.insert(PlayRecord(event))
        }
        for (songID, snapshot) in result.snapshots {
            if let record = existing[songID] {
                record.playCount = snapshot.playCount
                record.checkedAt = snapshot.checkedAt
            } else {
                modelContext.insert(SongSnapshot(songID: Int64(bitPattern: songID),
                                                 playCount: snapshot.playCount,
                                                 checkedAt: snapshot.checkedAt))
            }
        }
        if isFullLibrary {
            if let lastFullCheck {
                lastFullCheck.date = now
            } else {
                modelContext.insert(LibraryCheck(date: now))
            }
        }
        try modelContext.save()
        return events
    }

    public func events(in range: StatsRange) throws -> [PlayEvent] {
        var descriptor = FetchDescriptor<PlayRecord>(sortBy: [SortDescriptor(\.date)])
        if let interval = range.interval {
            let start = interval.start
            let end = interval.end
            let baseline = PlayEvent.Kind.baseline.rawValue
            descriptor.predicate = #Predicate { $0.date >= start && $0.date < end && $0.kindRaw != baseline }
        }
        return try modelContext.fetch(descriptor).map(\.event)
    }

    /// The statistics of a range. Plays that two devices saw are counted once.
    public func statistics(for range: StatsRange, calendar: Calendar = .current) throws -> PlayStatistics {
        PlayStatistics(events: PlayEventMerger.merge(try events(in: range)), range: range, calendar: calendar)
    }

    // MARK: - Sync

    /// Gives the events from before sync existed to this device. Call it once at launch.
    public func claimEventsWithoutDevice() throws {
        let descriptor = FetchDescriptor<PlayRecord>(predicate: #Predicate { $0.deviceID == "" })
        let records = try modelContext.fetch(descriptor)
        guard !records.isEmpty else { return }
        for record in records {
            record.deviceID = deviceID
            record.recordName = record.event.recordName
        }
        try modelContext.save()
    }

    /// Events of this device that are not in iCloud yet. Baseline plays stay on the device,
    /// because every device has its own baseline.
    public func eventsToUpload(limit: Int = 2000) throws -> [PlayEvent] {
        let baseline = PlayEvent.Kind.baseline.rawValue
        var descriptor = FetchDescriptor<PlayRecord>(
            predicate: #Predicate { !$0.isUploaded && $0.kindRaw != baseline && $0.deviceID != "" })
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor).map(\.event)
    }

    public func events(named recordNames: [String]) throws -> [PlayEvent] {
        let descriptor = FetchDescriptor<PlayRecord>(predicate: #Predicate { recordNames.contains($0.recordName) })
        return try modelContext.fetch(descriptor).map(\.event)
    }

    public func markUploaded(_ recordNames: [String]) throws {
        let descriptor = FetchDescriptor<PlayRecord>(predicate: #Predicate { recordNames.contains($0.recordName) })
        for record in try modelContext.fetch(descriptor) {
            record.isUploaded = true
        }
        try modelContext.save()
    }

    /// Marks all events of this device as not uploaded. Use it when the iCloud account changes.
    public func markAllForUpload() throws {
        let descriptor = FetchDescriptor<PlayRecord>(predicate: #Predicate { $0.isUploaded })
        for record in try modelContext.fetch(descriptor) where record.deviceID == deviceID {
            record.isUploaded = false
        }
        try modelContext.save()
    }

    /// Saves events that other devices made. An event that is already here is not saved again.
    /// - Returns: The number of new events.
    @discardableResult
    public func saveRemote(_ events: [PlayEvent]) throws -> Int {
        let others = events.filter { $0.deviceID != deviceID && $0.kind != .baseline }
        guard !others.isEmpty else { return 0 }
        let names = others.map(\.recordName)
        let known = Set(try modelContext.fetch(FetchDescriptor<PlayRecord>(
            predicate: #Predicate { names.contains($0.recordName) })).map(\.recordName))
        var added = 0
        for event in others where !known.contains(event.recordName) {
            modelContext.insert(PlayRecord(event, isUploaded: true))
            added += 1
        }
        try modelContext.save()
        return added
    }

    private func fetchLastFullCheck() throws -> LibraryCheck? {
        var descriptor = FetchDescriptor<LibraryCheck>()
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func snapshots(for songs: [LibrarySong]) throws -> [UInt64: SongSnapshot] {
        var descriptor = FetchDescriptor<SongSnapshot>()
        // A full library check reads all snapshots. A small check reads only the songs it needs.
        if songs.count <= 100 {
            let ids = songs.map { Int64(bitPattern: $0.id) }
            descriptor.predicate = #Predicate { ids.contains($0.songID) }
        }
        let records = try modelContext.fetch(descriptor)
        return Dictionary(records.map { (UInt64(bitPattern: $0.songID), $0) }, uniquingKeysWith: { first, _ in first })
    }
}
