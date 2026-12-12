#!/usr/bin/env bash
# Build in a fresh staging directory so subsequent runs cannot package old files.
set -euo pipefail
sdk=${1:?path to iPhoneOS10.3.sdk}
out=${2:?output directory}
mkdir -p "$out"
stage=$(mktemp -d "$out/build.XXXXXX")
app="$stage/Payload/iPlay3.app"
mkdir -p "$app"
cp ios/Info.plist "$app/"
build=${GITHUB_RUN_NUMBER:-1}
attempt=${GITHUB_RUN_ATTEMPT:-1}
[[ "$build" =~ ^[0-9]+$ && "$attempt" =~ ^[0-9]+$ ]]
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build.$attempt" "$app/Info.plist"
python3 tools/artwork.py "$app"
python3 tools/tone.py "$app"

# Match the ARMv7 SDK and classic linker used by iFrame3.
for name in PlayerApp AudioDeviceManager; do
    xcrun clang -target armv7-apple-ios9.0 -isysroot "$sdk" -fobjc-arc -fblocks -Os \
        -Werror=unguarded-availability -c "ios/$name.m" -o "$stage/$name.o"
done
# This SDK snapshot omits seven public libc exports from the ARMv7 linker metadata.
# The device's libSystem supplies them. Keep the real install name and re-exports.
mkdir -p "$stage/stubs"
awk '{print} /^exports:$/ {
  print "  - archs: [ armv7 ]"
  print "    symbols: [ _memcmp, _memcpy, _memmove, _memset, _strchr, _strcmp, _strncmp ]"
}' \
  "$sdk/usr/lib/libSystem.B.tbd" > "$stage/stubs/libSystem.tbd"
xcrun ld-classic -arch armv7 -platform_version ios 9.0 10.3 -syslibroot "$sdk" -L"$stage/stubs" \
    -o "$app/iPlay3" "$stage/PlayerApp.o" "$stage/AudioDeviceManager.o" -framework UIKit -framework Foundation \
    -framework AVFoundation -framework AudioToolbox -framework QuartzCore -framework CoreGraphics -lobjc -lSystem
codesign --force --sign - --timestamp=none --digest-algorithm=sha1 "$app"
codesign --verify "$app"
(cd "$stage" && /usr/bin/zip -qry iPlay3-armv7.ipa Payload)
cp "$stage/iPlay3-armv7.ipa" "$out/"

sed "s/^Version: .*/Version: 0.2.0-$build.$attempt/" ios/control > "$stage/control"
python3 tools/pack.py "$app" "$stage/control" "$out/iPlay3-armv7.deb"
python3 tools/verify.py "$out"
