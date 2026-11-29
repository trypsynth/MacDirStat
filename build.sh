#!/bin/sh
# Usage:
#   ./build.sh                     local build, ad hoc signed
#   ./build.sh release <profile>   Developer ID signed, notarized, zipped for sharing
set -e
cd "$(dirname "$0")"
app=MacDirStat.app
if [ "$1" = release ]; then
	profile=${2:?"give a notarytool keychain profile name"}
	identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p' | head -1)
	# Universal so friends on Intel Macs can run it too.
	swift build -c release --arch arm64 --arch x86_64
	bin=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/MacDirStat
else
	identity=-
	swift build -c release
	bin=.build/release/MacDirStat
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>MacDirStat</string>
	<key>CFBundleIdentifier</key><string>fyi.quin.macdirstat</string>
	<key>CFBundleName</key><string>MacDirStat</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>LSMinimumSystemVersion</key><string>15.0</string>
	<key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
EOF
# Notarization requires the hardened runtime and a secure timestamp.
codesign --force --options runtime $([ "$identity" = - ] && echo --timestamp=none || echo --timestamp) --sign "$identity" "$app"
if [ "$1" = release ]; then
	zip=MacDirStat.zip
	ditto -c -k --keepParent "$app" "$zip"
	xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
	xcrun stapler staple "$app"
	# Zip again so the shared copy carries the stapled ticket and opens offline.
	rm "$zip"
	ditto -c -k --keepParent "$app" "$zip"
	spctl --assess --type execute --verbose "$app"
	echo "Share $zip"
else
	echo "Built $app"
fi
