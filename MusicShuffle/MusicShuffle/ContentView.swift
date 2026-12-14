//
//  ContentView.swift
//  MusicShuffle
//

import MediaPlayer
import SwiftUI

enum AppTab: Hashable {
    case albums, artists, playlists, stats, settings
}

struct ContentView: View {
    let libraryAccess: MPMediaLibraryAuthorizationStatus
    @State private var selectedTab = AppTab.albums
    @State private var isShowingPlayer = false

    var body: some View {
        switch libraryAccess {
        case .authorized:
            TabView(selection: $selectedTab) {
                Tab("Albums", systemImage: "square.stack", value: .albums) {
                    AlbumsView()
                }
                Tab("Artists", systemImage: "music.microphone", value: .artists) {
                    ArtistsView { selectedTab = .albums }
                }
                Tab("Playlists", systemImage: "music.note.list", value: .playlists) {
                    PlaylistsView { selectedTab = .albums }
                }
                Tab("Stats", systemImage: "chart.bar", value: .stats) {
                    StatsView()
                }
                Tab("Settings", systemImage: "gearshape", value: .settings) {
                    SettingsView()
                }
            }
            .tabViewBottomAccessory {
                MiniPlayerView { isShowingPlayer = true }
            }
            .tabBarMinimizeBehavior(.onScrollDown)
            .sheet(isPresented: $isShowingPlayer) {
                PlayerView()
            }
        case .notDetermined:
            ProgressView()
        default:
            ContentUnavailableView {
                Label("No Access to Music", systemImage: "music.note")
            } description: {
                Text("Album Player needs access to your music library to play and count your music.")
            } actions: {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }
}

/// The artwork of a song, or a placeholder when the song has no artwork.
struct ArtworkView: View {
    let artwork: MPMediaItemArtwork?
    var size: CGFloat = 44
    var cornerRadius: CGFloat?

    var body: some View {
        Group {
            if let image = artwork?.image(at: CGSize(width: size * 3, height: size * 3)) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: cornerRadius ?? size / 10))
        .accessibilityHidden(true)
    }
}
