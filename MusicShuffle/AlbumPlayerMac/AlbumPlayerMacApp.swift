//
//  AlbumPlayerMacApp.swift
//  AlbumPlayerMac
//

import AppKit
import MusicShuffleCore
import SwiftData
import SwiftUI

/// The key of the "show the menu bar icon" setting.
let showMenuBarIconKey = "showMenuBarIcon"

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        LoginItem.enableByDefaultOnce()
    }

    /// The person opens the app again (from Applications or Spotlight) while it runs. If the icon is
    /// hidden, this is the only way to the app, so it shows the icon again.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        UserDefaults.standard.set(true, forKey: showMenuBarIconKey)
        return true
    }
}

/// A menu bar app. It counts the plays of the Music app on the Mac and, with iCloud sync on,
/// shares them with the iPhone app. It has no Dock icon and no main window.
@main
struct AlbumPlayerMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage(showMenuBarIconKey) private var showMenuBarIcon = true
    @State private var recorder: MacRecorder

    init() {
        let container: ModelContainer
        do {
            let folder = URL.applicationSupportDirectory.appending(path: "AlbumPlayer", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            container = try PlayHistoryStore.makeContainer(url: folder.appending(path: "PlayHistory.store"))
        } catch {
            fatalError("Could not open the play history: \(error)")
        }
        let recorder = MacRecorder(container: container)
        recorder.start()
        _recorder = State(initialValue: recorder)
    }

    var body: some Scene {
        MenuBarExtra("Album Player", systemImage: "rectangle.stack.fill", isInserted: $showMenuBarIcon) {
            MenuView()
                .environment(recorder)
        }
        .menuBarExtraStyle(.window)
    }
}
