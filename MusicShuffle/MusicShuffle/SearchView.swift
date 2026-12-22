//
//  SearchView.swift
//  MusicShuffle
//

import MediaPlayer
import SwiftUI

/// Opens as a sheet from the Albums screen. Searches the albums and artists of the library. Tap an album for the ways to play it.
/// Tap an artist for the albums of that artist.
struct SearchView: View {
    /// Called after the user starts to play something.
    let onPlay: () -> Void
    @State private var albums: [MPMediaItemCollection]?
    @State private var artists: [MPMediaItemCollection] = []
    @State private var searchText = ""
    @State private var selectedAlbum: MPMediaItemCollection?
    @State private var isSearching = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !matchingArtists.isEmpty {
                    Section("Artists") {
                        ForEach(matchingArtists, id: \.persistentID) { artist in
                            NavigationLink {
                                ArtistDetailView(artist: artist, onPlay: onPlay)
                            } label: {
                                HStack {
                                    ArtworkView(artwork: artist.representativeItem?.artwork)
                                    Text(artist.representativeItem?.artist ?? "Unknown Artist")
                                }
                            }
                        }
                    }
                }
                if !matchingAlbums.isEmpty {
                    Section("Albums") {
                        ForEach(matchingAlbums, id: \.persistentID) { album in
                            Button {
                                selectedAlbum = album
                            } label: {
                                HStack {
                                    ArtworkView(artwork: album.representativeItem?.artwork)
                                    VStack(alignment: .leading) {
                                        Text(album.representativeItem?.albumTitle ?? "Unknown Album")
                                            .foregroundStyle(.primary)
                                        Text(album.representativeItem?.albumArtist ?? album.representativeItem?.artist ?? "Unknown Artist")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .lineLimit(1)
                                }
                            }
                            .accessibilityHint("Shows the choices to play this album")
                        }
                    }
                }
            }
            .navigationTitle("Search")
            .searchable(text: $searchText, isPresented: $isSearching, prompt: "Album or Artist")
            .toolbar {
                Button("Done", systemImage: "checkmark") { dismiss() }
            }
            .overlay {
                if albums == nil {
                    ProgressView()
                } else if searchText.isEmpty {
                    ContentUnavailableView("Search Your Music", systemImage: "magnifyingglass",
                                           description: Text("Find an album, or an artist and the albums of that artist."))
                } else if matchingAlbums.isEmpty && matchingArtists.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .albumActions(for: $selectedAlbum, onPlay: onPlay)
            .task {
                async let allAlbums = MediaLibrary.albumCollections(byArtist: nil)
                async let allArtists = MediaLibrary.artists()
                artists = await allArtists
                albums = await allAlbums
            }
        }
    }

    private var matchingArtists: [MPMediaItemCollection] {
        guard !searchText.isEmpty else { return [] }
        return artists.filter { $0.representativeItem?.artist?.localizedStandardContains(searchText) == true }
    }

    private var matchingAlbums: [MPMediaItemCollection] {
        guard !searchText.isEmpty else { return [] }
        return (albums ?? []).filter { album in
            guard let item = album.representativeItem else { return false }
            return [item.albumTitle, item.albumArtist, item.artist].contains {
                $0?.localizedStandardContains(searchText) == true
            }
        }
    }
}

extension View {
    /// Shows the ways to play `album` when it is not `nil`:
    /// shuffle the library from it, shuffle the albums of its artist from it, or jump to it in the queue.
    func albumActions(for album: Binding<MPMediaItemCollection?>, onPlay: @escaping () -> Void) -> some View {
        modifier(AlbumActions(album: album, onPlay: onPlay))
    }
}

private struct AlbumActions: ViewModifier {
    @Environment(PlayerModel.self) private var player
    @Binding var album: MPMediaItemCollection?
    let onPlay: () -> Void

    func body(content: Content) -> some View {
        let item = album?.representativeItem
        let albumID = item?.albumPersistentID
        let queuePosition = albumID.flatMap { player.queueIndex(ofAlbum: $0) }
        content.confirmationDialog(item?.albumTitle ?? "Album",
                                   isPresented: Binding(get: { album != nil }, set: { if !$0 { album = nil } }),
                                   titleVisibility: .visible,
                                   presenting: album) { album in
            Button("Play and Shuffle the Library After It") {
                player.shuffleLibrary(startingWith: albumID)
                onPlay()
            }
            Button("Play and Shuffle \(item?.artist ?? "the Artist")") {
                player.shuffle(artist: album, firstAlbum: albumID)
                onPlay()
            }
            if let queuePosition {
                Button("Jump to It in the Current Queue") {
                    player.playAlbum(at: queuePosition)
                    onPlay()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(queuePosition == nil ? "This album is not in the current queue."
                                      : "This album is number \((queuePosition ?? 0) + 1) in the current queue.")
        }
    }
}
