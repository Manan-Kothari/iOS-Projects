//
//  AlbumsView.swift
//  MusicShuffle
//

import MediaPlayer
import SwiftUI

/// The first tab. It shows the albums of the queue in play order, as a grid or as a list.
struct AlbumsView: View {
    @Environment(PlayerModel.self) private var player
    @AppStorage(AlbumsLayout.storageKey) private var layout = AlbumsLayout.grid
    @State private var isShowingSearch = false

    var body: some View {
        NavigationStack {
            Group {
                switch layout {
                case .grid: AlbumGridView()
                case .list: QueueListView()
                }
            }
            .safeAreaInset(edge: .bottom) {
                if player.isForeignQueue {
                    foreignQueueBanner
                } else if player.isScopedQueue {
                    scopedQueueBanner
                }
            }
            .sheet(isPresented: $isShowingSearch) {
                SearchView { isShowingSearch = false }
            }
            .navigationTitle(player.queueTitle ?? "Albums")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Search", systemImage: "magnifyingglass") {
                        isShowingSearch = true
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if player.isLoadingQueue {
                        ProgressView()
                    } else {
                        Button("Shuffle Library", systemImage: "shuffle") {
                            player.shuffleLibrary()
                        }
                    }
                }
            }
        }
    }
}

extension AlbumsView {
    /// Shown when the queue has only an artist or a playlist.
    private var scopedQueueBanner: some View {
        VStack(spacing: 8) {
            Text("Playing only \(player.queueTitle ?? "this selection").")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Back to All Music", systemImage: "square.stack") {
                player.continueWithShuffledAlbums()
            }
            .buttonStyle(.bordered)
            .disabled(player.isLoadingQueue)
            .accessibilityHint("Keeps the song that plays, then continues with the albums of the whole library in a random order")
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    /// Shown when another app started the music. The app cannot see the queue of that app.
    private var foreignQueueBanner: some View {
        VStack(spacing: 8) {
            Text("This music started in another app, so only its album is shown.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Shuffle Albums After This One", systemImage: "shuffle") {
                player.continueWithShuffledAlbums()
            }
            .buttonStyle(.bordered)
            .disabled(player.isLoadingQueue)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

/// The album queue as a grid. Scroll sideways. Tap a cover to play that album, then the albums after it.
struct AlbumGridView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if player.albumCount == 0 {
            ContentUnavailableView("No Queue", systemImage: "square.stack",
                                   description: Text("Shuffle the library, an artist or a playlist to make a queue."))
        } else {
            AlbumGrid(count: player.albumCount, focus: player.albumNumber.map { $0 - 1 }) { album, side in
                AlbumGridCell(album: album, side: side)
            }
        }
    }
}

/// One cover with its text. The album that plays has a colored frame, a speaker badge and a tinted card.
private struct AlbumGridCell: View {
    @Environment(PlayerModel.self) private var player
    let album: Int
    let side: CGFloat

    var body: some View {
        let info = player.queueAlbum(at: album)
        let isCurrent = album + 1 == player.albumNumber
        Button {
            player.playAlbum(at: album)
        } label: {
            VStack(alignment: .leading, spacing: AlbumGrid<EmptyView>.captionGap) {
                CachedArtworkView(songs: player.queueAlbumSongs(at: album), cacheKey: info?.firstSong.albumPersistentID ?? 0, size: side)
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.tint, lineWidth: 4)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isCurrent {
                            Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(7)
                                .background(.tint, in: .circle)
                                .padding(8)
                        }
                    }
                    // Shadows are costly while scrolling, so only the current album has one.
                    .shadow(color: .black.opacity(isCurrent ? 0.3 : 0), radius: isCurrent ? 12 : 0, y: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(info?.firstSong.albumArtist ?? info?.firstSong.artist ?? "Unknown Artist")
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    Text(info?.firstSong.albumTitle ?? "Unknown Album")
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                .lineLimit(1)
                .frame(height: AlbumGrid<EmptyView>.captionHeight, alignment: .top)
            }
            .padding(6)
            .background {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 14).fill(.tint.opacity(0.18))
                }
            }
            .padding(-6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(info?.firstSong.albumTitle ?? "Unknown Album"), \(info?.firstSong.albumArtist ?? "")")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHint("Plays this album, then continues with the albums after it")
    }
}
