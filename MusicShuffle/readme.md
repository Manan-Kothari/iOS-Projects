# Music Player applicaton
This application shuffles your music on the system library by album. 

The app builds its own queue: the albums are in a random order, and the songs in each album stay in track order. It does not use the shuffle mode of the system music player.

Written in Swift and SwiftUI. Requires iOS 26 or later.

## Features

- Now Playing with previous and next song, and previous and next album.
- Artists: shuffle the albums of an artist, or pick an album to play first.
- Playlists: shuffle a playlist by album. The songs of each album stay in playlist order.
- Stats: plays, listening time, and top songs, artists and albums for a day, week, month, year, all time, or a custom range.

## How plays are counted

iOS gives apps no play history. It gives only a play count and a last played date for each song. These include plays in the Music app.

The app saves the play counts when it becomes active, in background refreshes, and a few seconds after a song stops in the app. An increase in a count is a new play:

- The most recent play gets the exact last played date.
- Other plays since the last check get the middle of the time between the two checks. The Stats screen shows how many plays have an estimated date.
- Plays from before the app first saw a song have no date. They count toward All Time only.

## Project layout

- `MusicShuffle.xcworkspace`: open this. Cmd+U builds the app and runs the tests.
- `MusicShuffle/`: the SwiftUI app.
- `MusicShuffleCore/`: a Swift package with the album queue, play counting, statistics and storage (SwiftData). It has no iOS-only code, so `swift test` in this folder runs the tests on a Mac.

To be added:

1. App icon artwork.

## Mac menu bar app and iCloud sync

`AlbumPlayerMac` is a menu bar app (no Dock icon). It reads the play counts of the Music app on the Mac,
with the iTunesLibrary framework. It checks when the song changes, every 15 minutes, and when the Mac wakes up.
The menu shows this week's plays, the sync state, "Check Music Library Now" and "Open at Login".

With iCloud sync on, the iPhone app and the Mac app share their play history through the private CloudKit
database of the iCloud account on the device. There is no sign-in screen in the apps. The iCloud account of the
device is the sign-in, and the apps show its state.

- Each device uploads its own plays and downloads the plays of the other devices.
- Both devices can see the same play, because the Music library syncs play counts. The statistics keep the plays
  of the one device that saw the most plays in that time, so a play is counted once (`PlayEventMerger`).
- Songs are matched across devices by title, artist and album, because the persistent IDs differ.
- Baseline plays (from before the app tracked a song) stay on the device.

The menu has "Show Menu Bar Icon". With the icon hidden, the app keeps counting plays. Open Album Player again
from Applications or Spotlight to show the icon. "Open at Login" turns on the first time the app runs from an
Applications folder. If you turn it off, it stays off.

### Turn iCloud sync on

iCloud (CloudKit) needs a paid Apple Developer Program account. A free Personal Team cannot use it.

1. In Xcode, sign in with the paid account, and set `DEVELOPMENT_TEAM` of both targets to that team.
2. `ICLOUD_ENABLED` is `YES` in the build settings of the project. Set it to `NO` to build with a free Personal Team.
   This selects `Entitlements/iOS-YES.entitlements` and `Entitlements/Mac-YES.entitlements`,
   and compiles the sync code (`ICLOUD_YES`).
3. Build both apps. Xcode makes the iCloud container `iCloud.MananKothari.MusicShuffle` for the team.

With `ICLOUD_ENABLED = NO`, both apps work on their own and do not use iCloud.

A Mac app with iCloud needs a Mac Development profile. Xcode makes it when it builds on a Mac that is registered
in the developer account. Xcode registers a Mac by itself when you build the app on that Mac (Cmd+R).

## Mac installer

`scripts/make-mac-installer.sh` builds a signed and notarized `.pkg` of the menu bar app in `build/installer/`.
Run it on the Mac that has the Developer ID certificates. Before the first run, add the "Developer ID
Application" and "Developer ID Installer" certificates in Xcode (Settings > Accounts > Manage Certificates).
Then store the notary login once: `xcrun notarytool store-credentials AlbumPlayerNotary`.
Raise `MARKETING_VERSION` in the project before each release.
