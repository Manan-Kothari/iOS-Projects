//
//  PlayerModel.swift
//  MusicShuffle
//
//  Created by MMan on 8/5/16.
//  Copyright © 2016 MananKothari. All rights reserved.
//

import MediaPlayer
import MusicShuffleCore
import Observation

/// Plays the music library as whole albums in a random order.
@Observable
final class PlayerModel {
    private(set) var nowPlaying: MPMediaItem?
    private(set) var isPlaying = false
    /// The name of what the queue plays, for example "Library" or an artist name.
    private(set) var queueTitle: String?
    /// The position of the current album in the queue, from 1. `nil` when the current song is not in our queue.
    private(set) var albumNumber: Int?
    /// `true` while the albums for a new queue are read from the library.
    private(set) var isLoadingQueue = false
    var albumCount: Int { queue.albumCount }
    /// `true` when the queue is only the album of a song that another app started.
    var isForeignQueue: Bool { queueTitle == nil && albumCount > 0 }

    /// Called with a song that can have a new play count: the previous song after a change, or the current song when playback stops.
    @ObservationIgnored var onSongChanged: ((MPMediaItem) -> Void)?

    // The system player keeps playing when the app is in the background. It shares its
    // queue and shuffle mode with the Music app, so the shuffle mode is set after each new queue.
    @ObservationIgnored private let player = MPMusicPlayerController.systemMusicPlayer
    // Observed, so that the queue screen updates when a new queue starts.
    private var queue = AlbumQueue<MPMediaItem>(albums: [])
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var adoptTask: Task<Void, Never>?

    init() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .MPMusicPlayerControllerNowPlayingItemDidChange,
                               object: player, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.nowPlayingItemChanged() }
            },
            center.addObserver(forName: .MPMusicPlayerControllerPlaybackStateDidChange,
                               object: player, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.playbackStateChanged() }
            },
        ]
        player.beginGeneratingPlaybackNotifications()
        nowPlaying = player.nowPlayingItem
        isPlaying = player.playbackState == .playing
    }

    /// The playback position of the current song. Read it from a `TimelineView`, because it is not observed.
    var currentTime: TimeInterval {
        let time = player.currentPlaybackTime
        return time.isFinite ? time : 0
    }

    // MARK: - Queues

    /// Brings back the queue that the app saved. Call it once at launch.
    ///
    /// It does not change what the system player plays. If nothing was saved and nothing plays,
    /// it makes a new shuffle of the library. If the system player plays a song that is not in the
    /// saved queue (a song from the Music app, for example), the queue shows the album of that song.
    func restoreQueue() {
        loadTask?.cancel()
        isLoadingQueue = true
        loadTask = Task {
            let saved = await QueueStorage.load()
            var albums: [[MPMediaItem]] = []
            if let saved {
                albums = await MediaLibrary.albums(withSongIDs: saved.albums)
            }
            guard !Task.isCancelled else { return }
            isLoadingQueue = false
            if let saved, !albums.isEmpty {
                queue = AlbumQueue(orderedAlbums: albums)
                queueTitle = saved.title
            } else if player.nowPlayingItem == nil {
                loadTask = nil
                prepareLibraryShuffle()
                return
            }
            nowPlayingItemChanged()
        }
    }

    /// Reads the state of the system player again. The system player can change while the app is
    /// in the background, because the Music app or the lock screen can control it.
    func refresh() {
        nowPlayingItemChanged()
        playbackStateChanged()
    }

    /// Makes a new album shuffle of the whole library. It does not replace a song that is playing.
    func prepareLibraryShuffle() {
        loadQueue(title: "Library", play: false) { await MediaLibrary.albums() }
    }

    /// The name of the queue that has all the albums of the library.
    static let libraryTitle = "Library"

    /// `true` when the queue has only the albums of an artist or a playlist.
    var isScopedQueue: Bool { queueTitle != nil && queueTitle != Self.libraryTitle }

    /// - Parameter albumID: An album to play first. The other albums follow in a random order.
    func shuffleLibrary(startingWith albumID: MPMediaEntityPersistentID? = nil) {
        loadQueue(title: Self.libraryTitle, play: true, firstAlbum: albumID) { await MediaLibrary.albums() }
    }

    /// The position in the queue (from 0) of the album with `albumID`, or `nil` when the queue does not have it.
    func queueIndex(ofAlbum albumID: MPMediaEntityPersistentID) -> Int? {
        queue.albumStartIndices.firstIndex { queue.songs[$0].albumPersistentID == albumID }
    }

    /// Keeps the current song and its position. The shuffled albums of the library follow the album of that song.
    /// Use it when another app started the music, because the app cannot see the queue of that app.
    func continueWithShuffledAlbums() {
        guard let item = player.nowPlayingItem else { return }
        let resume = (song: item, time: currentTime)
        loadQueue(title: "Library", play: isPlaying, firstAlbum: item.albumPersistentID, resuming: resume) {
            await MediaLibrary.albums()
        }
    }

    /// Plays the albums of an artist in a random order.
    /// - Parameter firstAlbum: An album to play first.
    func shuffle(artist: MPMediaItemCollection, firstAlbum: MPMediaEntityPersistentID? = nil) {
        guard let artistItem = artist.representativeItem else { return }
        let artistID = artistItem.artistPersistentID
        loadQueue(title: artistItem.artist ?? "Unknown Artist", play: true, firstAlbum: firstAlbum) {
            await MediaLibrary.albums(byArtist: artistID)
        }
    }

    /// Plays the songs of a playlist as albums in a random order.
    /// The songs in each album keep their playlist order.
    func shuffle(playlist: MPMediaPlaylist) {
        let playlistID = playlist.persistentID
        loadQueue(title: playlist.name ?? "Playlist", play: true) {
            await MediaLibrary.albums(inPlaylist: playlistID)
        }
    }

    /// Reads the albums off the main thread, then starts the queue. A new request cancels an earlier one.
    private func loadQueue(title: String,
                           play: Bool,
                           firstAlbum: MPMediaEntityPersistentID? = nil,
                           resuming: (song: MPMediaItem, time: TimeInterval)? = nil,
                           step: Int = 0,
                           albums readAlbums: @escaping @MainActor () async -> [[MPMediaItem]]) {
        loadTask?.cancel()
        isLoadingQueue = true
        loadTask = Task {
            let albums = await readAlbums()
            guard !Task.isCancelled else { return }
            isLoadingQueue = false
            // Do not replace a song that started to play while the albums were read.
            guard play || !isPlaying else { return }
            let first = firstAlbum.flatMap { id in albums.firstIndex { $0.first?.albumPersistentID == id } }
            // A step counts only when the album that plays stayed first. If the library does not have it,
            // the new queue starts at a library album, and that is the move.
            startQueue(albums: albums, firstAlbum: first, title: title, play: play, resuming: resuming,
                       step: first == nil ? 0 : step)
        }
    }

    private func startQueue(albums: [[MPMediaItem]], firstAlbum: Int?, title: String, play: Bool,
                            resuming: (song: MPMediaItem, time: TimeInterval)? = nil, step: Int = 0) {
        let newQueue = AlbumQueue(albums: albums, firstAlbum: firstAlbum)
        guard !newQueue.isEmpty else { return }
        queue = newQueue
        queueTitle = title

        saveQueue()

        player.setQueue(with: MPMediaItemCollection(items: queue.songs))
        //The queue order is the shuffle, so turn off the player's own shuffle
        player.shuffleMode = .off
        player.repeatMode = .all
        // To resume, start at the song that played, if the new queue has it.
        let resumeSong = resuming.flatMap { resume in
            queue.songs.first { $0.persistentID == resume.song.persistentID }
        }
        // The first album is at position 0. A step moves forward, or back around the end.
        let startAlbum = (step + queue.albumCount) % queue.albumCount
        player.nowPlayingItem = resumeSong ?? queue.songs[queue.albumStartIndices[startAlbum]]
        if play {
            player.play()
        } else {
            player.prepareToPlay()
        }
        if let resuming, resumeSong != nil {
            player.currentPlaybackTime = resuming.time
        }
        nowPlayingItemChanged()
    }

    // MARK: - Controls

    func playPause() {
        if player.playbackState == .playing {
            player.pause()
        } else {
            player.play()
        }
    }

    func nextSong() {
        player.skipToNextItem()
    }

    /// Goes to the start of the song. Near the start, goes to the previous song.
    func previousSong() {
        if currentTime > 3 {
            player.skipToBeginning()
        } else {
            player.skipToPreviousItem()
        }
    }

    func nextAlbum() {
        // The app cannot see the queue of another app. Add the shuffled library after the album, then go on.
        if continueForeignQueue(step: 1) { return }
        guard let current = currentSongIndex(),
              let next = queue.startOfNextAlbum(afterSongAt: current) else { return }
        play(songAt: next)
    }

    /// The app cannot see the queue of another app, so it does not know the album before. The albums
    /// of the shuffled library follow the album that plays, and the album before it is the last of them.
    func previousAlbum() {
        if continueForeignQueue(step: -1) { return }
        guard let current = currentSongIndex(),
              let previous = queue.startOfPreviousAlbum(beforeSongAt: current) else { return }
        play(songAt: previous)
    }

    /// Plays the song at `index` in our queue. Another app can replace the queue of the system player.
    /// The system player then ignores a song that is not in its queue, so our queue is set again first.
    private func play(songAt index: Int) {
        if !systemQueueIsOurs {
            player.setQueue(with: MPMediaItemCollection(items: queue.songs))
            player.shuffleMode = .off
            player.repeatMode = .all
        }
        player.nowPlayingItem = queue.songs[index]
        player.play()
    }

    /// `true` when the song that plays is at the same place in the system queue and in our queue.
    private var systemQueueIsOurs: Bool {
        guard let item = player.nowPlayingItem else { return false }
        let index = player.indexOfNowPlayingItem
        return queue.songs.indices.contains(index) && queue.songs[index].persistentID == item.persistentID
    }

    /// When another app started the music, adds the shuffled library after the album that plays.
    /// Then it starts the album `step` places after the one that plays (1 is the next album, -1 the album before).
    /// It sets the song one time only, because the system player can drop a second set that follows at once.
    /// Returns `false`, and does nothing, when the queue is not from another app.
    private func continueForeignQueue(step: Int) -> Bool {
        // `queueTitle` is `nil` when the queue is not ours. The song can also be missing from the library, for example a streamed song.
        guard queueTitle == nil, let item = player.nowPlayingItem else { return false }
        loadQueue(title: Self.libraryTitle, play: true, firstAlbum: item.albumPersistentID,
                  step: step) {
            await MediaLibrary.albums()
        }
        return true
    }

    /// Plays the album at position `album` in the queue (from 0), then continues with the albums after it.
    func playAlbum(at album: Int) {
        guard let songs = queue.songIndices(ofAlbumAt: album) else { return }
        play(songAt: songs.lowerBound)
    }

    /// The first song and the number of songs of the album at position `album` in the queue (from 0).
    func queueAlbum(at album: Int) -> (firstSong: MPMediaItem, songCount: Int)? {
        guard let songs = queue.songIndices(ofAlbumAt: album) else { return nil }
        return (queue.songs[songs.lowerBound], songs.count)
    }

    /// The songs of the album at position `album` in the queue (from 0).
    func queueAlbumSongs(at album: Int) -> [MPMediaItem] {
        guard let songs = queue.songIndices(ofAlbumAt: album) else { return [] }
        return Array(queue.songs[songs])
    }

    func seek(to time: TimeInterval) {
        player.currentPlaybackTime = time
    }

    // MARK: - Player state

    //The index of the now playing item in queue.songs.
    //The Music app can change the system queue, so check that the item at the player's index is the same song.
    private func currentSongIndex() -> Int? {
        guard let item = player.nowPlayingItem else { return nil }
        let index = player.indexOfNowPlayingItem
        if queue.songs.indices.contains(index), queue.songs[index].persistentID == item.persistentID {
            return index
        }
        return queue.songs.firstIndex { $0.persistentID == item.persistentID }
    }

    private func nowPlayingItemChanged() {
        let previous = nowPlaying
        nowPlaying = player.nowPlayingItem
        albumNumber = currentSongIndex().flatMap { queue.albumIndex(containingSongAt: $0) }.map { $0 + 1 }
        if nowPlaying != nil, albumNumber == nil {
            adoptAlbumOfNowPlaying()
        }
        if let previous, previous.persistentID != nowPlaying?.persistentID {
            onSongChanged?(previous)
        }
    }

    /// The system player plays a song that is not in our queue. The Music app, or another app, started it.
    /// The system does not tell us its queue, so show the album of the song.
    private func adoptAlbumOfNowPlaying() {
        guard let item = nowPlaying, !isLoadingQueue else { return }
        let albumID = item.albumPersistentID
        adoptTask?.cancel()
        adoptTask = Task {
            let songs = await MediaLibrary.album(of: albumID)
            guard !Task.isCancelled, !songs.isEmpty, currentSongIndex() == nil else { return }
            queue = AlbumQueue(orderedAlbums: [songs])
            queueTitle = nil
            albumNumber = currentSongIndex().flatMap { queue.albumIndex(containingSongAt: $0) }.map { $0 + 1 }
        }
    }

    private func saveQueue() {
        let saved = SavedQueue(title: queueTitle ?? "Library",
                               albums: queue.albums.map { $0.map(\.persistentID) })
        Task { await QueueStorage.save(saved) }
    }

    private func playbackStateChanged() {
        isPlaying = player.playbackState == .playing
        // A song that ends or is paused can have a new play count.
        if !isPlaying, let nowPlaying {
            onSongChanged?(nowPlaying)
        }
    }
}
