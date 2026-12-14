//
//  MacRecorder.swift
//  AlbumPlayerMac
//

import AppKit
import MusicShuffleCore
import Observation
import os
import SwiftData

/// Finds new plays in the Music app and saves them in the play history.
///
/// The Music app tells other apps when the song changes. The recorder then reads the play counts
/// of the library. It also reads them every 15 minutes and when the Mac wakes up.
@Observable
final class MacRecorder {
    /// Changes when new plays arrive, from this Mac or from iCloud, so that views reload.
    private(set) var revision = 0
    private(set) var isChecking = false
    private(set) var lastCheck: Date?
    private(set) var errorMessage: String?
    private(set) var syncState = SyncState.off

    enum SyncState: Equatable {
        /// This build has no iCloud capability.
        case off
        case checking
        case ready
        case noAccount
        case unavailable
    }

    @ObservationIgnored private let storeTask: Task<PlayHistoryStore, Never>
    @ObservationIgnored private var libraryCheck: Task<Void, Never>?
    @ObservationIgnored private var scheduledCheck: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let logger = Logger(subsystem: "MananKothari.AlbumPlayerMac", category: "Recorder")
    #if ICLOUD_YES
    @ObservationIgnored private var cloud: CloudSync?
    #endif

    init(container: ModelContainer) {
        let deviceID = Self.deviceID
        // Make the store off the main thread, so that its model context does its work off the main thread.
        storeTask = Task.detached { PlayHistoryStore(modelContainer: container, deviceID: deviceID) }
    }

    var store: PlayHistoryStore {
        get async { await storeTask.value }
    }

    /// A name for this Mac that stays the same between launches.
    private static var deviceID: String {
        let key = "deviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = "mac-" + UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    func start() {
        // The Music app posts this when the song or the playback state changes.
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck(after: 8) }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleCheck(after: 20) }
        })

        Task {
            await checkLibrary()
            await startSync()
            // A check every 15 minutes catches plays that no notification announced.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                await checkLibrary()
            }
        }
    }

    /// Checks the library soon. The next notification replaces a check that did not start yet.
    func scheduleCheck(after seconds: Double) {
        scheduledCheck?.cancel()
        scheduledCheck = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await checkLibrary()
        }
    }

    /// Reads the play counts of the whole library. A call during a check waits for that check.
    func checkLibrary() async {
        if let libraryCheck {
            return await libraryCheck.value
        }
        let check = Task {
            isChecking = true
            defer { isChecking = false }
            do {
                let songs = try await MusicLibrary.songs()
                let newPlays = try await store.reconcile(songs, isFullLibrary: true)
                lastCheck = .now
                errorMessage = nil
                if !newPlays.isEmpty {
                    revision += 1
                    #if ICLOUD_YES
                    cloud?.eventsAdded(newPlays)
                    #endif
                }
            } catch {
                logger.error("Could not check the library: \(error)")
                errorMessage = "Could not read the Music library: \(error.localizedDescription)"
            }
        }
        libraryCheck = check
        await check.value
        libraryCheck = nil
    }

    // MARK: - iCloud sync

    private func startSync() async {
        #if ICLOUD_YES
        syncState = .checking
        let sync = CloudSync(
            containerIdentifier: "iCloud.MananKothari.MusicShuffle",
            store: await store,
            stateURL: URL.applicationSupportDirectory.appending(path: "AlbumPlayer/cloud-state.json"),
            onRemoteChange: { [weak self] in
                Task { @MainActor in self?.revision += 1 }
            })
        cloud = sync
        await refreshSyncState()
        await sync.start()
        #endif
    }

    func refreshSyncState() async {
        #if ICLOUD_YES
        guard let cloud else { return }
        switch await cloud.accountState() {
        case .available: syncState = .ready
        case .noAccount: syncState = .noAccount
        default: syncState = .unavailable
        }
        #endif
    }

    func syncNow() async {
        #if ICLOUD_YES
        await refreshSyncState()
        await cloud?.syncNow()
        #endif
    }
}
