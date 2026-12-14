//
//  SettingsView.swift
//  MusicShuffle
//

import SwiftUI

/// The light or dark appearance of the app.
enum AppAppearance: String, CaseIterable, Identifiable {
    /// Follows the iOS setting.
    case system
    case light
    case dark

    static let storageKey = "appearance"

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `nil` lets iOS decide.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// How the Albums tab shows the album queue.
enum AlbumsLayout: String, CaseIterable, Identifiable {
    case grid
    case list

    static let storageKey = "albumsLayout"

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .grid: "Grid"
        case .list: "List"
        }
    }
}

struct SettingsView: View {
    @Environment(StatsRecorder.self) private var recorder
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system
    @AppStorage(AlbumsLayout.storageKey) private var layout = AlbumsLayout.grid

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Albums", selection: $layout) {
                        ForEach(AlbumsLayout.allCases) { layout in
                            Text(layout.title).tag(layout)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Albums")
                } footer: {
                    Text("How the Albums tab shows the album order of the queue.")
                }

                syncSection

                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("System uses the light or dark setting of your iPhone.")
                }
            }
            .task { await recorder.refreshSyncState() }
            .navigationTitle("Settings")
        }
    }
}

private extension SettingsView {
    /// The iCloud sync with the Mac app. The iCloud account of the iPhone is the sign-in.
    @ViewBuilder
    var syncSection: some View {
        Section {
            switch recorder.syncState {
            case .off:
                Label("Off in this build", systemImage: "icloud.slash")
            case .checking:
                HStack { Text("Checking iCloud"); Spacer(); ProgressView() }
            case .ready:
                Label("Signed in to iCloud", systemImage: "checkmark.icloud")
                Button("Sync Now") { Task { await recorder.syncNow() } }
            case .noAccount:
                Label("Not signed in to iCloud", systemImage: "icloud.slash")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            case .unavailable:
                Label("iCloud is not available right now", systemImage: "exclamationmark.icloud")
            }
        } header: {
            Text("iCloud Sync")
        } footer: {
            Text("Sync shares your play history with Album Player on your Mac. Sign in to iCloud in the Settings app of your iPhone.")
        }
    }
}
