import CloudKit
import Foundation
import Testing
@testable import MusicShuffleCore

struct CloudSyncTests {
    @Test func anEventSurvivesTheTripToICloudAndBack() throws {
        let event = PlayEvent(songID: UInt64.max - 5, title: "Intro", artist: "Ezra Collective",
                              albumArtist: "Ezra Collective", albumTitle: "Dance, No One's Watching",
                              date: date("2026-12-01T10:00:00Z"), count: 3, duration: 82.5, kind: .estimated,
                              windowStart: date("2026-12-01T08:00:00Z"), deviceID: "mac-1")
        let zone = CKRecordZone.ID(zoneName: "PlayHistory", ownerName: CKCurrentUserDefaultName)
        let record = CloudSync.record(for: event, zoneID: zone)

        #expect(record.recordID.recordName == event.recordName)
        #expect(CloudSync.event(from: record) == event)
    }

    @Test func aRecordWithMissingFieldsIsIgnored() {
        let zone = CKRecordZone.ID(zoneName: "PlayHistory", ownerName: CKCurrentUserDefaultName)
        let record = CKRecord(recordType: "PlayEvent", recordID: CKRecord.ID(recordName: "x", zoneID: zone))
        #expect(CloudSync.event(from: record) == nil)
    }

    @Test func theRecordNameIsTheSameEachTime() {
        let event = PlayEvent(songID: 7, title: "A", artist: "B", albumArtist: "B", albumTitle: "C",
                              date: date("2026-12-01T10:00:00Z"), count: 1, duration: 100, kind: .exact, deviceID: "phone")
        #expect(event.recordName == event.recordName)
        #expect(event.recordName.hasPrefix("phone|7|"))
    }
}
