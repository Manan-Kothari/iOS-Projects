//
//  MiniPlayerView.swift
//  MusicShuffle
//

import MediaPlayer
import SwiftUI

/// The small player above the tab bar. Tap it to open the full player.
struct MiniPlayerView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    ArtworkView(artwork: player.nowPlaying?.artwork, size: 36, cornerRadius: 6)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(player.nowPlaying?.title ?? "Not Playing")
                            .font(.subheadline.weight(.semibold))
                        if placement != .inline, let artist = player.nowPlaying?.artist {
                            Text(artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the player")

            Button(player.isPlaying ? "Pause" : "Play",
                   systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                   action: player.playPause)
                .contentTransition(.symbolEffect(.replace))
            Button("Next Song", systemImage: "forward.fill", action: player.nextSong)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal)
        .disabled(player.nowPlaying == nil)
    }
}
