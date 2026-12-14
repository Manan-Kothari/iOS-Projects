//
//  LoginItem.swift
//  AlbumPlayerMac
//

import os
import ServiceManagement

/// The "open at login" setting of the app.
enum LoginItem {
    private static let didSetDefaultKey = "didSetDefaultOpenAtLogin"
    private static let logger = Logger(subsystem: "MananKothari.AlbumPlayerMac", category: "LoginItem")

    /// Turns on "open at login" the first time the app runs, and never again. If the person turns it off
    /// later, it stays off.
    ///
    /// A login item points to the place where the app is. A build folder can be deleted, so the app
    /// does this only when it runs from an Applications folder. It tries again when the app is moved there.
    static func enableByDefaultOnce() {
        guard !UserDefaults.standard.bool(forKey: didSetDefaultKey), isInApplicationsFolder else { return }
        UserDefaults.standard.set(true, forKey: didSetDefaultKey)
        do {
            try SMAppService.mainApp.register()
        } catch {
            logger.error("Could not turn on open at login: \(error)")
        }
    }

    static var isInApplicationsFolder: Bool {
        let path = Bundle.main.bundleURL.path
        return path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }
}
