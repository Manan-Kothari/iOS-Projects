//
//  MusicLibrary.swift
//  AlbumPlayerMac
//

import iTunesLibrary
import MusicShuffleCore

/// Reads the songs of the Music app, with their play counts.
enum MusicLibrary {
    /// Reads the whole library. A library with tens of thousands of songs takes a few seconds,
    /// so this runs off the main thread.
    @concurrent
    nonisolated static func songs() async throws -> [LibrarySong] {
        let library = try ITLibrary(apiVersion: "1.1")
        return library.allMediaItems
            .filter { $0.mediaKind == .kindSong }
            .map(LibrarySong.init)
    }
}

extension LibrarySong {
    /// The same fallbacks as the iPhone app, so that a song has the same key on both devices.
    nonisolated init(_ item: ITLibMediaItem) {
        let artist = item.artist?.name ?? "Unknown Artist"
        self.init(id: item.persistentID.uint64Value,
                  title: item.title.isEmpty ? "Unknown Title" : item.title,
                  artist: artist,
                  albumArtist: item.album.albumArtist ?? artist,
                  albumTitle: item.album.title ?? "Unknown Album",
                  playCount: item.playCount,
                  lastPlayedDate: item.lastPlayedDate,
                  duration: Double(item.totalTime) / 1000,
                  albumTrackCount: Int(item.album.trackCount))
    }
}
