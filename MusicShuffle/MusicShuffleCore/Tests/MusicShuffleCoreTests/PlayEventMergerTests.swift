import Foundation
import Testing
@testable import MusicShuffleCore

struct PlayEventMergerTests {
    func play(_ device: String, _ time: String, count: Int = 1, kind: PlayEvent.Kind = .exact,
              windowStart: String? = nil, title: String = "Intro", artist: String = "Ezra Collective",
              songID: UInt64 = 1) -> PlayEvent {
        PlayEvent(songID: songID, title: title, artist: artist, albumArtist: artist, albumTitle: "Dance",
                  date: date(time), count: count, duration: 180, kind: kind,
                  windowStart: windowStart.map(date), deviceID: device)
    }

    @Test func oneDeviceIsNotChanged() {
        let events = [play("phone", "2026-12-01T10:00:00Z"), play("phone", "2026-12-01T10:02:00Z")]
        #expect(PlayEventMerger.merge(events) == events)
    }

    @Test func thePlayOfTwoDevicesCountsOnce() {
        // The Mac saw the play at 10:00. The iPhone read the date from the library a little later.
        let events = [play("mac", "2026-12-01T10:00:00Z"), play("phone", "2026-12-01T10:00:40Z")]
        let merged = PlayEventMerger.merge(events)
        #expect(merged.count == 1)
        #expect(merged.first?.deviceID == "mac")
    }

    @Test func differentSongIDsStillMatch() {
        // The iPhone and the Mac give different IDs to a song. The title, artist and album match them.
        let events = [play("mac", "2026-12-01T10:00:00Z", songID: 111),
                      play("phone", "2026-12-01T10:00:05Z", title: "INTRO", artist: "ezra collective", songID: 999)]
        #expect(PlayEventMerger.merge(events).count == 1)
    }

    @Test func playsFarApartBothCount() {
        let events = [play("mac", "2026-12-01T10:00:00Z"), play("phone", "2026-12-01T15:00:00Z")]
        #expect(PlayEventMerger.merge(events).count == 2)
    }

    @Test func differentSongsAreNotMerged() {
        let events = [play("mac", "2026-12-01T10:00:00Z", title: "A"), play("phone", "2026-12-01T10:00:00Z", title: "B")]
        #expect(PlayEventMerger.merge(events).count == 2)
    }

    @Test func anEstimatedPlayThatTheOtherDeviceSawIsDropped() {
        // The iPhone app was closed, so it only knows 2 plays happened in 8 hours.
        // The Mac saw both plays at the time they happened.
        let phone = play("phone", "2026-12-01T14:00:00Z", count: 2, kind: .estimated, windowStart: "2026-12-01T10:00:00Z")
        let events = [phone, play("mac", "2026-12-01T11:00:00Z"), play("mac", "2026-12-01T16:00:00Z")]
        let merged = PlayEventMerger.merge(events)
        #expect(merged.reduce(0) { $0 + $1.count } == 2)
        #expect(merged.allSatisfy { $0.deviceID == "mac" })
    }

    @Test func theDeviceThatSawMorePlaysWins() {
        let phone = play("phone", "2026-12-01T14:00:00Z", count: 3, kind: .estimated, windowStart: "2026-12-01T10:00:00Z")
        let events = [phone, play("mac", "2026-12-01T11:00:00Z")]
        let merged = PlayEventMerger.merge(events)
        #expect(merged.count == 1)
        #expect(merged.first?.deviceID == "phone")
        #expect(merged.first?.count == 3)
    }

    @Test func baselinePlaysPassThrough() {
        var baseline = play("phone", "2026-12-01T10:00:00Z", count: 40, kind: .baseline)
        baseline.deviceID = "phone"
        let events = [baseline, play("mac", "2026-12-01T10:00:00Z"), play("phone", "2026-12-01T10:00:30Z")]
        let merged = PlayEventMerger.merge(events)
        #expect(merged.filter { $0.kind == .baseline }.count == 1)
        #expect(merged.filter { $0.kind != .baseline }.count == 1)
    }

    @Test func statisticsRankASongOnceAcrossDevices() {
        let events = [play("mac", "2026-12-01T10:00:00Z", songID: 111), play("mac", "2026-12-02T10:00:00Z", songID: 111),
                      play("phone", "2026-12-03T10:00:00Z", songID: 999)]
        let statistics = PlayStatistics(events: PlayEventMerger.merge(events), range: .current(.allTime), calendar: utcCalendar)
        #expect(statistics.topSongs.count == 1)
        #expect(statistics.topSongs.first?.plays == 3)
    }
}
