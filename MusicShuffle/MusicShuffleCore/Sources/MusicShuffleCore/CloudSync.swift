//
//  CloudSync.swift
//  MusicShuffleCore
//

import CloudKit
import Foundation
import os
import Synchronization

/// Syncs the play events of this device with iCloud, and brings in the events of the other devices.
///
/// The iPhone app and the Mac app each save the plays that they see. Each device uploads its own
/// events to the private iCloud database of the person. Then it downloads the events of the other
/// devices. The person signs in with the iCloud account of the device, and the app has no
/// sign-in screen of its own.
///
/// The app needs the iCloud (CloudKit) capability. A free developer account does not have it.
/// Do not make a `CloudSync` in a build without that capability, because CloudKit stops the app.
public final class CloudSync: CKSyncEngineDelegate, @unchecked Sendable {
    public enum AccountState: Sendable, Equatable {
        case unknown
        /// The device has an iCloud account and the sync works.
        case available
        /// The person did not sign in to iCloud on this device.
        case noAccount
        /// A restriction, such as a parental control, blocks iCloud.
        case restricted
        case temporarilyUnavailable
    }

    static let zoneID = CKRecordZone.ID(zoneName: "PlayHistory", ownerName: CKCurrentUserDefaultName)
    static let recordType = "PlayEvent"

    private let container: CKContainer
    private let store: PlayHistoryStore
    private let stateURL: URL
    private let onRemoteChange: @Sendable () -> Void
    private let engine = Mutex<CKSyncEngine?>(nil)
    private let logger = Logger(subsystem: "MusicShuffleCore", category: "CloudSync")

    /// - Parameters:
    ///   - containerIdentifier: The iCloud container, for example "iCloud.MananKothari.MusicShuffle".
    ///     Both apps use the same container.
    ///   - stateURL: A file where the sync keeps its place between launches.
    ///   - onRemoteChange: Called after events of another device arrive.
    public init(containerIdentifier: String,
                store: PlayHistoryStore,
                stateURL: URL,
                onRemoteChange: @escaping @Sendable () -> Void = {}) {
        container = CKContainer(identifier: containerIdentifier)
        self.store = store
        self.stateURL = stateURL
        self.onRemoteChange = onRemoteChange
    }

    public func accountState() async -> AccountState {
        switch try? await container.accountStatus() {
        case .available: .available
        case .noAccount: .noAccount
        case .restricted: .restricted
        case .temporarilyUnavailable: .temporarilyUnavailable
        default: .unknown
        }
    }

    /// Starts the sync. It uploads the events that are not in iCloud yet.
    public func start() async {
        try? await store.claimEventsWithoutDevice()

        var configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                       stateSerialization: loadState(),
                                                       delegate: self)
        configuration.automaticallySync = true
        let syncEngine = CKSyncEngine(configuration)
        syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
        engine.withLock { $0 = syncEngine }
        await enqueueUploads()
    }

    /// Uploads new events of this device.
    public func eventsAdded(_ events: [PlayEvent]) {
        let changes = events.filter { $0.kind != .baseline && !$0.deviceID.isEmpty }
            .map { CKSyncEngine.PendingRecordZoneChange.saveRecord(recordID(of: $0)) }
        guard !changes.isEmpty else { return }
        engine.withLock { $0?.state.add(pendingRecordZoneChanges: changes) }
    }

    /// Downloads and uploads changes now, without waiting for the system.
    public func syncNow() async {
        guard let syncEngine = engine.withLock({ $0 }) else { return }
        do {
            try await syncEngine.fetchChanges()
            try await syncEngine.sendChanges()
        } catch {
            logger.error("Sync failed: \(error)")
        }
    }

    // MARK: - CKSyncEngineDelegate

    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization)

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                // The events that this device made before the person signed in need an upload.
                try? await store.markAllForUpload()
                await enqueueUploads()
            case .switchAccounts:
                // The new account has none of our events. Start again with a new state.
                try? FileManager.default.removeItem(at: stateURL)
                try? await store.markAllForUpload()
                await start()
            case .signOut:
                break
            @unknown default:
                break
            }

        case .fetchedRecordZoneChanges(let changes):
            let events = changes.modifications.compactMap { Self.event(from: $0.record) }
            guard !events.isEmpty else { return }
            do {
                if try await store.saveRemote(events) > 0 {
                    onRemoteChange()
                }
            } catch {
                logger.error("Could not save events from iCloud: \(error)")
            }

        case .sentRecordZoneChanges(let sent):
            var uploaded = sent.savedRecords.map(\.recordID.recordName)
            for failure in sent.failedRecordSaves {
                switch failure.error.code {
                case .serverRecordChanged:
                    // The record is already in iCloud, so the event is uploaded.
                    uploaded.append(failure.record.recordID.recordName)
                case .zoneNotFound:
                    syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                    syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(failure.record.recordID)])
                default:
                    logger.error("Could not upload an event: \(failure.error)")
                }
            }
            try? await store.markUploaded(uploaded)
            if !uploaded.isEmpty {
                await enqueueUploads()
            }

        default:
            break
        }
    }

    public func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                          syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let batch = Array(syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }.prefix(400))
        guard !batch.isEmpty else { return nil }

        let names = batch.compactMap { change -> String? in
            if case .saveRecord(let id) = change { id.recordName } else { nil }
        }
        let events = (try? await store.events(named: names)) ?? []
        let byName = Dictionary(events.map { ($0.recordName, $0) }, uniquingKeysWith: { first, _ in first })
        let zoneID = Self.zoneID
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: batch) { recordID in
            byName[recordID.recordName].map { Self.record(for: $0, zoneID: zoneID) }
        }
    }

    // MARK: - Helpers

    private func enqueueUploads() async {
        guard let events = try? await store.eventsToUpload(), !events.isEmpty else { return }
        eventsAdded(events)
    }

    private func recordID(of event: PlayEvent) -> CKRecord.ID {
        CKRecord.ID(recordName: event.recordName, zoneID: Self.zoneID)
    }

    private func loadState() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: stateURL, options: .atomic)
    }

    static func record(for event: PlayEvent, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: recordType,
                              recordID: CKRecord.ID(recordName: event.recordName, zoneID: zoneID))
        record["songID"] = Int64(bitPattern: event.songID)
        record["title"] = event.title
        record["artist"] = event.artist
        record["albumArtist"] = event.albumArtist
        record["albumTitle"] = event.albumTitle
        record["date"] = event.date
        record["count"] = Int64(event.count)
        record["duration"] = event.duration
        record["kind"] = event.kind.rawValue
        record["deviceID"] = event.deviceID
        record["windowStart"] = event.windowStart
        record["albumTrackCount"] = Int64(event.albumTrackCount)
        return record
    }

    static func event(from record: CKRecord) -> PlayEvent? {
        guard record.recordType == recordType,
              let songID = record["songID"] as? Int64,
              let title = record["title"] as? String,
              let artist = record["artist"] as? String,
              let albumArtist = record["albumArtist"] as? String,
              let albumTitle = record["albumTitle"] as? String,
              let date = record["date"] as? Date,
              let count = record["count"] as? Int64,
              let duration = record["duration"] as? Double,
              let kindRaw = record["kind"] as? String,
              let kind = PlayEvent.Kind(rawValue: kindRaw),
              let deviceID = record["deviceID"] as? String else { return nil }
        return PlayEvent(songID: UInt64(bitPattern: songID), title: title, artist: artist,
                         albumArtist: albumArtist, albumTitle: albumTitle, date: date, count: Int(count),
                         duration: duration, kind: kind,
                         windowStart: record["windowStart"] as? Date, deviceID: deviceID,
                         albumTrackCount: Int((record["albumTrackCount"] as? Int64) ?? 0))
    }
}
