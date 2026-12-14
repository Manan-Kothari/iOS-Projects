//
//  ReplayCardView.swift
//  MusicShuffle
//

import MusicShuffleCore
import SwiftUI

/// What the share card shows. It is made from the statistics of one time range.
struct ReplayCardData {
    struct Entry: Identifiable {
        let id: String
        let title: String
        let detail: String?
        let plays: Int
    }

    let headline: String
    let rangeTitle: String
    let totalPlays: Int
    let minutesListened: Int
    let songs: [Entry]
    let artists: [Entry]
    let albums: [Entry]
    let theme: ReplayTheme

    init(statistics: PlayStatistics) {
        func entries(_ items: [RankedItem], count: Int) -> [Entry] {
            items.prefix(count).map { Entry(id: $0.id, title: $0.title, detail: $0.subtitle, plays: $0.plays) }
        }
        let unit = statistics.range.unit
        headline = switch unit {
        case .day: "My Day"
        case .week: "My Week"
        case .month: "My Month"
        case .year: "My Year"
        case .allTime: "My All-Time"
        case .custom: "My"
        }
        rangeTitle = statistics.range.title
        totalPlays = statistics.totalPlays
        minutesListened = Int((statistics.listeningTime / 60).rounded())
        songs = entries(statistics.topSongs, count: 5)
        artists = entries(statistics.topArtists, count: 3)
        albums = entries(statistics.topAlbums, count: 3)
        theme = ReplayTheme(unit)
    }

    /// For previews and tests of the card.
    init(headline: String, rangeTitle: String, totalPlays: Int, minutesListened: Int,
         songs: [Entry], artists: [Entry], albums: [Entry], theme: ReplayTheme) {
        self.headline = headline
        self.rangeTitle = rangeTitle
        self.totalPlays = totalPlays
        self.minutesListened = minutesListened
        self.songs = songs
        self.artists = artists
        self.albums = albums
        self.theme = theme
    }
}

/// The colors of the card. Each time range has its own, as in the Spotify and Apple Music recaps.
struct ReplayTheme {
    let colors: [Color]

    init(_ unit: StatsUnit) {
        colors = switch unit {
        case .day: [Color(red: 0.98, green: 0.45, blue: 0.20), Color(red: 0.85, green: 0.15, blue: 0.40)]
        case .week: [Color(red: 0.55, green: 0.22, blue: 0.95), Color(red: 0.95, green: 0.25, blue: 0.55)]
        case .month: [Color(red: 0.05, green: 0.55, blue: 0.75), Color(red: 0.25, green: 0.25, blue: 0.85)]
        case .year: [Color(red: 0.95, green: 0.55, blue: 0.10), Color(red: 0.80, green: 0.10, blue: 0.20)]
        case .allTime: [Color(red: 0.10, green: 0.10, blue: 0.14), Color(red: 0.45, green: 0.30, blue: 0.10)]
        case .custom: [Color(red: 0.05, green: 0.60, blue: 0.45), Color(red: 0.10, green: 0.35, blue: 0.55)]
        }
    }
}

/// The picture that the person shares. It is 360 by 640 points (9:16), which fits a story and a message.
struct ReplayCardView: View {
    static let size = CGSize(width: 360, height: 640)

    let data: ReplayCardData

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: data.theme.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(.white.opacity(0.08))
                .frame(width: 320)
                .offset(x: 150, y: -110)
            Circle()
                .fill(.white.opacity(0.06))
                .frame(width: 240)
                .offset(x: -110, y: 470)

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        Text(data.headline)
                        Text("Replay")
                    }
                    .font(.system(size: 40, weight: .black, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text(data.rangeTitle)
                        .font(.callout.weight(.medium))
                        .opacity(0.85)
                }

                HStack(alignment: .top, spacing: 28) {
                    stat(data.minutesListened.formatted(), "minutes listened")
                    stat(data.totalPlays.formatted(), "plays")
                }
                .padding(.vertical, 2)

                section("Top Songs", data.songs, showsDetail: true)
                section("Top Artists", data.artists, showsDetail: false)
                section("Top Albums", data.albums, showsDetail: false)

                Spacer(minLength: 0)
            }
            .padding(24)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .clipped()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .font(.caption)
                .opacity(0.8)
        }
    }

    private func section(_ title: String, _ entries: [ReplayCardData.Entry], showsDetail: Bool) -> some View {
        VStack(alignment: .leading, spacing: showsDetail ? 6 : 3) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold))
                .tracking(1.5)
                .opacity(0.7)
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.system(size: showsDetail ? 18 : 15, weight: .heavy, design: .rounded))
                        .frame(width: 18, alignment: .trailing)
                        .opacity(0.9)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(entry.title)
                            .font(showsDetail ? .subheadline.weight(.semibold) : .footnote.weight(.semibold))
                        if showsDetail, let detail = entry.detail {
                            Text(detail)
                                .font(.caption2)
                                .opacity(0.75)
                        }
                    }
                    .lineLimit(1)
                }
            }
        }
    }
}
