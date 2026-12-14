//
//  StatsRecorder.swift
//  MusicShuffle
//

import BackgroundTasks
import MediaPlayer
import MusicShuffleCore
import Observation
import os
import SwiftData

/// Finds new plays in the music library and saves them in the play history.
///
/// The library keeps a play count for each song, which includes plays in the Music app.
/// The recorder checks all play counts when the app becomes active, and again 20 and 90 seconds later.
/// It also checks them in background refreshes. iOS suspends the app, so plays in the Music app
/// are found at the next check. Their times are estimated, with the exact time for the latest play.
/// It also checks one song shortly after that song stops playing in the app.
/// The library reads and the database work run off the main thread.
@Observable
final class StatsRecorder {
    static let refreshTaskIdentifier = "MananKothari.MusicShuffle.statsRefresh"

    /// Changes after each check that finds new plays, so that views reload.
    private(set) var revision = 0
    private(set) var isCheckingLibrary = false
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
    @ObservationIgnored private var catchUpTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "MananKothari.MusicShuffle", category: "Stats")
    #if ICLOUD_YES
    @ObservationIgnored private var cloud: CloudSync?
    #endif

    init(container: ModelContainer) {
        // Make the store off the main thread, so that its model context does its work off the main thread.
        let deviceID = Self.deviceID
        storeTask = Task.detached { PlayHistoryStore(modelContainer: container, deviceID: deviceID) }
    }

    /// A name for this iPhone that stays the same between launches. Sync uses it to tell devices apart.
    private static var deviceID: String {
        let key = "deviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = "ios-" + UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    var store: PlayHistoryStore {
        get async { await storeTask.value }
    }

    /// Checks the play counts of the whole library. A call during a check waits for that check.
    func checkLibrary() async {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { return }
        if let libraryCheck {
            return await libraryCheck.value
        }
        let check = Task {
            isCheckingLibrary = true
            let songs = await MediaLibrary.songs()
            await save(songs, isFullLibrary: true)
            isCheckingLibrary = false
        }
        libraryCheck = check
        await check.value
        libraryCheck = nil
    }

    /// Checks the library now, then twice more. The library can take a minute to update the play
    /// counts of songs that played in the Music app, so the first check can miss the last song.
    /// Call `cancelCatchUp()` when the app goes to the background.
    func catchUp() {
        catchUpTask?.cancel()
        catchUpTask = Task {
            await checkLibrary()
            for delay in [20, 90] {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                await checkLibrary()
            }
        }
    }

    func cancelCatchUp() {
        catchUpTask?.cancel()
        catchUpTask = nil
    }

    /// Checks one song. The library can take a short time to update the play count after a song ends.
    func checkSong(id: MPMediaEntityPersistentID) async {
        try? await Task.sleep(for: .seconds(5))
        await save(await MediaLibrary.songs(withID: id), isFullLibrary: false)
    }

    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskIdentifier)
        // iOS decides the real time. It runs refreshes more often for apps that the user opens often.
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.error("Could not schedule the stats refresh: \(error)")
        }
    }

    private func save(_ songs: [LibrarySong], isFullLibrary: Bool) async {
        do {
            let newPlays = try await store.reconcile(songs, isFullLibrary: isFullLibrary)
            if !newPlays.isEmpty {
                revision += 1
                #if ICLOUD_YES
                cloud?.eventsAdded(newPlays)
                #endif
            }
        } catch {
            logger.error("Could not save play counts: \(error)")
        }
    }

    // MARK: - iCloud sync

    /// Starts the iCloud sync with the Mac app. It does nothing in a build without the iCloud capability.
    func startSync() async {
        #if ICLOUD_YES
        guard cloud == nil else { return }
        syncState = .checking
        let sync = CloudSync(
            containerIdentifier: "iCloud.MananKothari.MusicShuffle",
            store: await store,
            stateURL: URL.applicationSupportDirectory.appending(path: "cloud-state.json"),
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

    /// Downloads and uploads changes now.
    func syncNow() async {
        #if ICLOUD_YES
        await refreshSyncState()
        await cloud?.syncNow()
        #endif
    }
}
