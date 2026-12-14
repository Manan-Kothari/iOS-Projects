//
//  QueueStorage.swift
//  MusicShuffle
//

import Foundation

/// The album queue as saved on disk: the name of the queue and the song IDs of each album, in play order.
nonisolated struct SavedQueue: Codable, Sendable {
    var title: String
    var albums: [[UInt64]]
}

/// Keeps the queue between launches, so that the app can show the album order again after iOS closes it.
enum QueueStorage {
    private nonisolated static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "queue.json")
    }

    @concurrent
    nonisolated static func save(_ queue: SavedQueue) async {
        do {
            try FileManager.default.createDirectory(at: URL.applicationSupportDirectory,
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(queue).write(to: fileURL, options: .atomic)
        } catch {
            // The queue is a convenience. The system player keeps playing without it.
        }
    }

    @concurrent
    nonisolated static func load() async -> SavedQueue? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SavedQueue.self, from: data)
    }

    @concurrent
    nonisolated static func clear() async {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
