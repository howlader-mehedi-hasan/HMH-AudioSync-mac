#!/bin/bash
# Local packaging only. Never stages, pushes, uploads or signs anything.
set -euo pipefail
cd "$(dirname "$0")/.."
mac=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
mobile=$(sed -n 's/.*android:versionName="\([^"]*\)".*/\1/p' Android/AndroidManifest.xml)
[[ "$mac" =~ ^[0-9]+(\.[0-9]+)+$ && "$mobile" =~ ^[0-9]+(\.[0-9]+)+$ ]]
dir="dist/v$mac"
app="HMH AudioSync.app"
apk="HMH-Audio-Receive-$mobile.apk"
tools="${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/${BUILD_TOOLS:-36.0.0}"
[[ "$(plutil -extract CFBundleShortVersionString raw "$dir/$app/Contents/Info.plist")" == "$mac" ]]
codesign --verify --deep --strict "$dir/$app"
cmp Resources/Guide-BN.html "$dir/$app/Contents/Resources/Guide-BN.html"
(cd "Android/releases/v$mobile" && shasum -a 256 -c SHA256SUMS)
"$tools/apksigner" verify "Android/releases/v$mobile/$apk"
mkdir -p .build
work=$(mktemp -d "$PWD/.build/package.XXXXXX")
cp "Android/releases/v$mobile/$apk" Resources/Guide-BN.html TEST-REPORT.md "$work/"
(cd "$dir" && zip -q -X -r "$work/HMH-AudioSync-Mac.zip" "$app" -x '*/.DS_Store')
mobilefiles=(Android/AndroidManifest.xml Android/src Android/res Android/tests Android/.gitignore Android/build.sh Android/README.md Android/UPGRADE-PLAN-BN.md Android/PLAYBACK-FIX-BN.md)
zip -q -X -r "$work/HMH-Audio-Receive-Source-$mobile.zip" "${mobilefiles[@]}" -x '*/.DS_Store'
zip -q -X -r "$work/HMH-AudioSync-Source.zip" Sources Tests Tools Resources Driver README.md Makefile TEST-REPORT.md ROADMAP-BN.md RELEASES-BN.md .gitignore "${mobilefiles[@]}" -x '*/.DS_Store'
for file in "$work"/*.zip; do
  unzip -tq "$file"
  if unzip -Z1 "$file" | grep -E '(^|/)(\.signing|\.git|\.build|build|releases)(/|$)|\.(p12|keystore|jks|pem|key)$'; then exit 1; fi
done
(cd "$work" && shasum -a 256 *.zip *.apk Guide-BN.html TEST-REPORT.md > SHA256SUMS)
if [[ -e "$dir/SHA256SUMS" && ! -f "$dir/$apk" ]]; then
    dir="dist/v$mac-android-$mobile"
    mkdir -p "$dir"
fi
cp "$work"/* "$dir/"
(cd "$dir" && shasum -a 256 -c SHA256SUMS)
echo "Local release: $dir"
