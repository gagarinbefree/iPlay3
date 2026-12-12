#!/usr/bin/env bash
# Build in a fresh staging directory so subsequent runs cannot package old files.
set -euo pipefail
sdk=${1:?path to iPhoneOS10.3.sdk}
out=${2:?output directory}
mkdir -p "$out"
stage=$(mktemp -d "$out/build.XXXXXX")
app="$stage/Payload/iPlay3.app"
mkdir -p "$app" "$stage/debian/Applications" "$stage/debian/DEBIAN"
cp ios/Info.plist "$app/"
build=${GITHUB_RUN_NUMBER:-1}
attempt=${GITHUB_RUN_ATTEMPT:-1}
[[ "$build" =~ ^[0-9]+$ && "$attempt" =~ ^[0-9]+$ ]]
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build.$attempt" "$app/Info.plist"
python3 tools/artwork.py "$app"
python3 tools/tone.py "$app"

# Match the ARMv7 SDK and classic linker used by iFrame3.
xcrun clang -target armv7-apple-ios9.0 -isysroot "$sdk" -fobjc-arc -fblocks -Os \
    -Werror=unguarded-availability -c ios/PlayerApp.m -o "$stage/PlayerApp.o"
xcrun ld-classic -arch armv7 -platform_version ios 9.0 10.3 -syslibroot "$sdk" \
    -o "$app/iPlay3" "$stage/PlayerApp.o" -framework UIKit -framework Foundation \
    -framework AVFoundation -framework QuartzCore -framework CoreGraphics -lobjc -lSystem
codesign --force --sign - --timestamp=none --digest-algorithm=sha1 "$app"
codesign --verify "$app"
(cd "$stage" && /usr/bin/zip -qry iPlay3-armv7.ipa Payload)
cp "$stage/iPlay3-armv7.ipa" "$out/"
cp -R "$app" "$stage/debian/Applications/"
sed "s/^Version: .*/Version: 0.1.0-$build.$attempt/" ios/control > "$stage/debian/DEBIAN/control"
dpkg-deb --root-owner-group -Zgzip --build "$stage/debian" "$out/iPlay3-armv7.deb"
python3 tools/verify.py "$out"
