//
//  CachedArtworkView.swift
//  MusicShuffle
//

import MediaPlayer
import SwiftUI

/// Keeps decoded cover images, so that a cover that scrolls back into view shows at once.
nonisolated final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        // About 60 MB of pixels. The cache drops the oldest covers first.
        cache.totalCostLimit = 60_000_000
    }

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    /// Reads the cover off the main thread, shrinks it and decodes it, so that scrolling does not stop to do it.
    /// It uses the first song of `songs` that has artwork.
    @concurrent
    func load(_ songs: SendableSongs, key: String, pixelSize: CGFloat) async -> UIImage? {
        if let cached = image(forKey: key) { return cached }
        for song in songs.items.prefix(12) {
            guard let artwork = song.artwork,
                  let full = artwork.image(at: CGSize(width: pixelSize, height: pixelSize)) else { continue }
            // The library gives the image at its full size. Shrink it to what the screen needs.
            let image = full.preparingThumbnail(of: CGSize(width: pixelSize, height: pixelSize))
                ?? full.preparingForDisplay() ?? full
            let cost = Int(image.size.width * image.scale * image.size.height * image.scale * 4)
            cache.setObject(image, forKey: key as NSString, cost: cost)
            return image
        }
        return nil
    }
}

/// Songs that can cross to another thread. The app only reads their artwork there.
nonisolated struct SendableSongs: @unchecked Sendable {
    let items: [MPMediaItem]
}

/// The cover of a song. It loads the image in the background and keeps it in `ArtworkCache`.
/// - Parameter cacheKey: Names the cover. Songs of one album can share a key.
struct CachedArtworkView: View {
    /// The songs of the album. The cover is the artwork of the first song that has one.
    let songs: [MPMediaItem]
    let cacheKey: UInt64
    let size: CGFloat
    var cornerRadius: CGFloat = 8

    @State private var image: UIImage?

    private var key: String { "\(cacheKey)-\(Int(size))" }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: size * 0.3))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
        .task(id: key) {
            if let cached = ArtworkCache.shared.image(forKey: key) {
                image = cached
                return
            }
            image = nil
            guard !songs.isEmpty else { return }
            // Twice the size in points gives a sharp image on the iPhone screen.
            image = await ArtworkCache.shared.load(SendableSongs(items: songs), key: key, pixelSize: size * 2)
        }
    }
}
