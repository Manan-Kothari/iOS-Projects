//
//  MenuView.swift
//  AlbumPlayerMac
//

import MusicShuffleCore
import ServiceManagement
import SwiftUI

/// The window of the menu bar item: this week at a glance, the sync state and a few actions.
struct MenuView: View {
    @Environment(MacRecorder.self) private var recorder
    @State private var statistics: PlayStatistics?
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage(showMenuBarIconKey) private var showMenuBarIcon = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            week
            Divider()
            syncSection
            Divider()
            actions
        }
        .padding(16)
        .frame(width: 320)
        .task(id: recorder.revision) { await load() }
        .task { await recorder.refreshSyncState() }
    }

    private var header: some View {
        HStack {
            Label("Album Player", systemImage: "rectangle.stack.fill")
                .font(.headline)
            Spacer()
            if recorder.isChecking {
                ProgressView().controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var week: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This Week")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            if let statistics, statistics.totalPlays > 0 {
                HStack(spacing: 24) {
                    tile(statistics.totalPlays.formatted(), "plays")
                    tile(Int((statistics.listeningTime / 60).rounded()).formatted(), "minutes")
                }
                ForEach(Array(statistics.topSongs.prefix(3).enumerated()), id: \.element.id) { index, song in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(song.title).lineLimit(1)
                            if let subtitle = song.subtitle {
                                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            } else {
                Text("No plays yet this week.")
                    .foregroundStyle(.secondary)
            }
            if let message = recorder.errorMessage {
                Text(message).font(.caption).foregroundStyle(.red)
            } else if let lastCheck = recorder.lastCheck {
                Text("Checked \(lastCheck, format: .relative(presentation: .named))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title2.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("iCloud Sync")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            switch recorder.syncState {
            case .off:
                Text("Off in this build. It needs a paid Apple Developer account. See the readme.")
                    .font(.caption).foregroundStyle(.secondary)
            case .checking:
                Text("Checking the iCloud account…").font(.caption)
            case .ready:
                Label("Signed in to iCloud", systemImage: "checkmark.icloud")
                Button("Sync Now") { Task { await recorder.syncNow() } }
            case .noAccount:
                Label("Not signed in to iCloud", systemImage: "icloud.slash")
                Button("Open iCloud Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings") {
                        NSWorkspace.shared.open(url)
                    }
                }
            case .unavailable:
                Label("iCloud is not available right now", systemImage: "exclamationmark.icloud")
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Check Music Library Now") { Task { await recorder.checkLibrary() } }
                .disabled(recorder.isChecking)
            Toggle("Open at Login", isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
            if SMAppService.mainApp.status == .requiresApproval {
                Button("Allow in Login Items Settings…") { SMAppService.openSystemSettingsLoginItems() }
                    .font(.caption)
            }
            if let loginError {
                Text(loginError).font(.caption).foregroundStyle(.red)
            }
            Toggle("Show Menu Bar Icon", isOn: $showMenuBarIcon)
            Text("The app keeps counting plays when the icon is hidden. To show the icon again, open Album Player from Applications or Spotlight.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Quit Album Player") { NSApplication.shared.terminate(nil) }
        }
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func load() async {
        statistics = try? await recorder.store.statistics(for: .current(.week))
    }
}
