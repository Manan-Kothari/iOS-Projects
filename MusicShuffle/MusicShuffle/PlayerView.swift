//
//  PlayerView.swift
//  MusicShuffle
//

import AVFoundation
import AVKit
import MediaPlayer
import SwiftUI

/// The full player. The layout follows the Music app: large artwork, the title,
/// a time bar, the controls, the volume, and the output button.
struct PlayerView: View {
    @Environment(PlayerModel.self) private var player
    @State private var routeName = currentRouteName()
    @State private var isShowingQueue = false

    var body: some View {
        let item = player.nowPlaying
        VStack(alignment: .leading, spacing: 0) {
            // The artwork is as large as the space allows, up to a square that fills the width.
            GeometryReader { space in
                let side = max(0, min(space.size.width, space.size.height))
                ArtworkView(artwork: item?.artwork, size: side, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
                    .scaleEffect(player.isPlaying ? 1 : 0.86)
                    .animation(.smooth, value: player.isPlaying)
                    .frame(width: space.size.width, height: space.size.height)
            }
            .padding(.top, 24)
            .padding(.bottom, 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(item?.title ?? "Not Playing")
                    .font(.title3.bold())
                Text(item?.artist ?? " ")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.65))
                Text(item?.albumTitle ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.45))
            }
            .lineLimit(1)

            if let duration = item?.playbackDuration, duration > 0 {
                ProgressSection(duration: duration)
                    .padding(.top, 20)
            }

            transportControls
                .padding(.vertical, 28)

            VolumeSlider()
                .frame(height: 34)

            bottomBar
                .padding(.top, 20)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 8)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .presentationDragIndicator(.visible)
        .presentationBackground { background(for: item) }
        .sheet(isPresented: $isShowingQueue) {
            QueueView()
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification).map({ _ in }) {
                routeName = currentRouteName()
            }
        }
    }

    private func background(for item: MPMediaItem?) -> some View {
        let color = item?.artwork?.image(at: CGSize(width: 40, height: 40))?.dominantColor ?? Color(white: 0.25)
        return LinearGradient(colors: [color, .black], startPoint: .top, endPoint: .bottom)
            .opacity(0.9)
            .background(.black)
            .animation(.easeInOut(duration: 0.6), value: item?.persistentID)
    }

    private var transportControls: some View {
        HStack {
            Button("Previous Song", systemImage: "backward.fill", action: player.previousSong)
                .font(.system(size: 34))
            Spacer()
            Button(player.isPlaying ? "Pause" : "Play",
                   systemImage: player.isPlaying ? "pause.fill" : "play.fill",
                   action: player.playPause)
                .font(.system(size: 52))
                .contentTransition(.symbolEffect(.replace))
            Spacer()
            Button("Next Song", systemImage: "forward.fill", action: player.nextSong)
                .font(.system(size: 34))
        }
        .padding(.horizontal, 24)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }

    // The output button, the album skip buttons and the queue.
    private var bottomBar: some View {
        HStack(alignment: .top) {
            Button("Previous Album", systemImage: "chevron.backward.2", action: player.previousAlbum)
                .frame(width: 44, height: 44)
                .disabled(player.albumNumber == nil)
            Spacer()
            VStack(spacing: 2) {
                RoutePicker()
                    .frame(width: 44, height: 44)
                Text(routeName)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer()
            Button("Queue", systemImage: "list.bullet") { isShowingQueue = true }
                .frame(width: 44, height: 44)
            Spacer()
            Button("Next Album", systemImage: "chevron.forward.2", action: player.nextAlbum)
                .frame(width: 44, height: 44)
                .disabled(player.albumNumber == nil)
        }
        .font(.title3)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.75))
    }
}

/// The time bar. It reads the playback position twice a second.
private struct ProgressSection: View {
    @Environment(PlayerModel.self) private var player
    let duration: TimeInterval
    @State private var scrubTime: TimeInterval?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let time = min(scrubTime ?? player.currentTime, duration)
            VStack(spacing: 6) {
                Slider(value: Binding(get: { time }, set: { scrubTime = $0 }),
                       in: 0...duration) { editing in
                    if !editing, let scrubTime {
                        player.seek(to: scrubTime)
                        self.scrubTime = nil
                    }
                }
                .tint(.white.opacity(0.7))
                HStack {
                    Text(Duration.seconds(time), format: .time(pattern: .minuteSecond))
                    Spacer()
                    Text("−\(Duration.seconds(duration - time).formatted(.time(pattern: .minuteSecond)))")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

/// The system volume slider.
private struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        MPVolumeView(frame: .zero)
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// The system button that opens the list of outputs: AirPlay, Bluetooth speakers and headphones.
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor.white.withAlphaComponent(0.75)
        picker.activeTintColor = .white
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// The name of the current audio output, for example "Speaker" or "Bedroom".
private func currentRouteName() -> String {
    AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "iPhone"
}

extension UIImage {
    /// The average color of the image, made darker so that white text reads well on it.
    var dominantColor: Color? {
        guard let cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        let color = UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                            blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return Color(hue: hue, saturation: saturation, brightness: min(brightness, 0.45))
    }
}
