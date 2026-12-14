//
//  PlayEvent.swift
//  MusicShuffleCore
//

import Foundation

/// A song in the music library, with the play data that the library keeps.
public struct LibrarySong: Hashable, Sendable {
    public var id: UInt64
    public var title: String
    public var artist: String
    public var albumArtist: String
    public var albumTitle: String
    /// The total number of plays, from this app, the Music app, and synced devices.
    public var playCount: Int
    /// The date of the most recent play. The library does not keep older play dates.
    public var lastPlayedDate: Date?
    public var duration: TimeInterval
    /// The number of tracks on the album. It is 0 when the library does not know it.
    public var albumTrackCount: Int

    public init(id: UInt64,
                title: String,
                artist: String,
                albumArtist: String,
                albumTitle: String,
                playCount: Int,
                lastPlayedDate: Date?,
                duration: TimeInterval,
                albumTrackCount: Int = 0) {
        self.id = id
        self.title = title
        self.artist = artist
        self.albumArtist = albumArtist
        self.albumTitle = albumTitle
        self.playCount = playCount
        self.lastPlayedDate = lastPlayedDate
        self.duration = duration
        self.albumTrackCount = albumTrackCount
    }
}

/// One or more plays of a song at one date.
public struct PlayEvent: Hashable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        /// The date is the last played date from the library.
        case exact
        /// The plays occurred between two play count checks.
        /// The date is the middle of that interval.
        case estimated
        /// Plays from before the app started to track the song.
        /// These plays count toward all-time totals only.
        case baseline
    }

    public var songID: UInt64
    public var title: String
    public var artist: String
    public var albumArtist: String
    public var albumTitle: String
    public var date: Date
    public var count: Int
    /// The length of one play of the song.
    public var duration: TimeInterval
    public var kind: Kind
    /// For an estimated play: the time of the previous check. The plays occurred between this date and
    /// `windowEnd`. It is `nil` for other plays.
    public var windowStart: Date?
    /// The device that saw the plays. It is empty for plays that were saved before sync existed.
    public var deviceID: String
    /// The number of tracks on the album. It is 0 when it is not known.
    public var albumTrackCount: Int

    public init(songID: UInt64,
                title: String,
                artist: String,
                albumArtist: String,
                albumTitle: String,
                date: Date,
                count: Int,
                duration: TimeInterval,
                kind: Kind,
                windowStart: Date? = nil,
                deviceID: String = "",
                albumTrackCount: Int = 0) {
        self.songID = songID
        self.title = title
        self.artist = artist
        self.albumArtist = albumArtist
        self.albumTitle = albumTitle
        self.date = date
        self.count = count
        self.duration = duration
        self.kind = kind
        self.windowStart = windowStart
        self.deviceID = deviceID
        self.albumTrackCount = albumTrackCount
    }

    public init(song: LibrarySong, date: Date, count: Int, kind: Kind, windowStart: Date? = nil) {
        self.init(songID: song.id,
                  title: song.title,
                  artist: song.artist,
                  albumArtist: song.albumArtist,
                  albumTitle: song.albumTitle,
                  date: date,
                  count: count,
                  duration: song.duration,
                  kind: kind,
                  windowStart: windowStart,
                  albumTrackCount: song.albumTrackCount)
    }

    /// The end of the time in which estimated plays occurred. The date is the middle of that time.
    public var windowEnd: Date? {
        windowStart.map { date.addingTimeInterval(date.timeIntervalSince($0)) }
    }

    /// Names the song in the same way on every device. The persistent IDs of the iPhone and the Mac
    /// differ for the same song, so the title, artist and album are the key.
    public var songKey: String {
        [title, artist, albumTitle]
            .map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines) }
            .joined(separator: "\u{1F}")
    }

    /// The name of the iCloud record of this event. It is the same each time, so a second upload
    /// of the same event does not make a second record.
    public var recordName: String {
        "\(deviceID)|\(songID)|\(Int64(date.timeIntervalSince1970 * 1000))|\(kind.rawValue)"
    }

    public var listeningTime: TimeInterval { duration * Double(count) }
}
