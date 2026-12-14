//
//  ReplayShareView.swift
//  MusicShuffle
//

import MusicShuffleCore
import SwiftUI

/// Shows the share card of one time range and the button that shares it as a picture.
/// The share sheet of iOS lists Messages, Instagram and the other apps that take pictures.
struct ReplayShareView: View {
    let statistics: PlayStatistics
    @Environment(\.dismiss) private var dismiss
    @State private var picture: UIImage?

    private var data: ReplayCardData { ReplayCardData(statistics: statistics) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                GeometryReader { space in
                    let scale = min(space.size.width / ReplayCardView.size.width,
                                    space.size.height / ReplayCardView.size.height)
                    ReplayCardView(data: data)
                        .scaleEffect(scale)
                        .frame(width: ReplayCardView.size.width * scale,
                               height: ReplayCardView.size.height * scale)
                        .clipShape(.rect(cornerRadius: 20))
                        .shadow(radius: 12, y: 6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let picture {
                    ShareLink(item: Image(uiImage: picture),
                              subject: Text("My Replay"),
                              message: Text("\(data.headline) Replay · \(data.rangeTitle)"),
                              preview: SharePreview("\(data.headline) Replay", image: Image(uiImage: picture))) {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: 260)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    ProgressView()
                }
            }
            .padding()
            .navigationTitle("Share Replay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done", systemImage: "checkmark") { dismiss() }
            }
            .task(id: statistics) {
                picture = ReplayShareView.render(data)
            }
        }
    }

    /// The card as a picture of 1080 by 1920 pixels.
    static func render(_ data: ReplayCardData) -> UIImage? {
        let renderer = ImageRenderer(content: ReplayCardView(data: data))
        renderer.scale = 3
        return renderer.uiImage
    }
}
