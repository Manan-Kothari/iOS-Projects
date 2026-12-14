#!/bin/bash
# Builds a signed and notarized installer (.pkg) of the Album Player menu bar app.
# Run it on the Mac that has the Developer ID certificates. See readme.md, "Mac installer".
#
# Needed once, before the first run:
#   1. Xcode > Settings > Accounts > Manage Certificates: add "Developer ID Application"
#      and "Developer ID Installer".
#   2. xcrun notarytool store-credentials AlbumPlayerNotary
#      (Apple ID, team ID BV24EU3A45, and an app-specific password from appleid.apple.com.)
set -euo pipefail

cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

TEAM=BV24EU3A45
PROFILE="${NOTARY_PROFILE:-AlbumPlayerNotary}"
OUT=build/installer
rm -rf "$OUT"
mkdir -p "$OUT"

INSTALLER_ID=$(security find-identity -v | grep "Developer ID Installer" | head -1 | sed -E 's/.*"(.*)"/\1/' || true)
if [ -z "$INSTALLER_ID" ]; then
    echo "No 'Developer ID Installer' certificate in the keychain. Add it in Xcode > Settings > Accounts." >&2
    exit 1
fi

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>teamID</key><string>$TEAM</string>
    <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST

echo "==> Archive"
xcodebuild archive \
    -project MusicShuffle.xcodeproj -scheme AlbumPlayerMac \
    -destination 'generic/platform=macOS' \
    -archivePath "$OUT/AlbumPlayerMac.xcarchive" \
    ICLOUD_ENABLED=YES -allowProvisioningUpdates

echo "==> Export with Developer ID"
xcodebuild -exportArchive \
    -archivePath "$OUT/AlbumPlayerMac.xcarchive" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -exportPath "$OUT/export" -allowProvisioningUpdates

APP=$(ls -d "$OUT"/export/*.app | head -1)
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")

echo "==> Notarize the app"
ditto -c -k --keepParent "$APP" "$OUT/app.zip"
xcrun notarytool submit "$OUT/app.zip" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"

echo "==> Build the installer"
PKG="$OUT/AlbumPlayer-$VERSION.pkg"
productbuild --component "$APP" /Applications --sign "$INSTALLER_ID" "$PKG"

echo "==> Notarize the installer"
xcrun notarytool submit "$PKG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$PKG"

echo "==> Check"
spctl -a -vvv -t install "$PKG"
echo "Done: $PKG"
