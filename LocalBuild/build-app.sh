#!/bin/zsh
# Builds this fork into an .app with the Command Line Tools only (no Xcode).
# Compiled artwork and the upstream translations come from an installed official DockDoor.app.
#
#   LocalBuild/build-app.sh [debug|release]
#   OFFICIAL_APP=...  official DockDoor.app to take resources from; default: the copy in LocalBuild/official
#   SIGN_IDENTITY=... codesign identity; "-" (ad hoc) makes macOS ask for permissions after every build
set -euo pipefail

here=${0:A:h}
config=${1:-release}
official=${OFFICIAL_APP:-$here/official/DockDoor}
[[ -d $official ]] || official=/Applications/DockDoor.app
identity=${SIGN_IDENTITY:--}
jobs=${JOBS:-3}
name="DockDoor Taskbar"
final="$here/dist/$name.app"
app="$here/dist/.partial/$name.app"

[[ -d $official ]] || { print -u2 "Official DockDoor.app not found. Set OFFICIAL_APP."; exit 1 }

# SDK 27 turned @State into a macro whose plug-in ships only with Xcode, so use the newest SDK 26.
sdk=$(print -l /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk(N-/nOn) | head -1)
[[ -n $sdk ]] || { print -u2 "No macOS 26 SDK in the Command Line Tools."; exit 1 }

args=(--package-path "$here" -c "$config" --sdk "$sdk" -j "$jobs")
nice -n 15 swift build "${args[@]}"
bin=$(swift build "${args[@]}" --show-bin-path)

rm -rf "$app"
# Keeps Spotlight from offering this copy next to the installed app.
mkdir -p "$here/dist" && touch "$here/dist/.metadata_never_index"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
# SwiftPM records the deployment target as the SDK. macOS then runs the app in its macOS 13
# compatibility mode, where the settings sidebar is drawn away from where it takes clicks.
sdk_version=$(plutil -extract Version raw "$sdk/SDKSettings.plist")
min_version=$(otool -l "$bin/DockDoor" | awk '$1 == "minos" {print $2; exit}')
vtool -set-build-version macos "$min_version" "$sdk_version" -replace -output "$app/Contents/MacOS/DockDoor" "$bin/DockDoor" 2>/dev/null \
    || { print -u2 "Could not record SDK $sdk_version in the app."; exit 1 }
chmod +x "$app/Contents/MacOS/DockDoor"
ditto "$official/Contents/Resources" "$app/Contents/Resources"
cp "$here/../DockDoor/DockDoor.sdef" "$here/../LICENSE" "$here/../NOTICE" "$here/../Packages/WindowTaskbar/TRADEMARK.md" "$app/Contents/Resources/"
for b in "$bin"/*.bundle(N); do rm -rf "$app/Contents/Resources/${b:t}"; ditto "$b" "$app/Contents/Resources/${b:t}"; done
ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"

# DockDoor finds this library through its bundle, so it has to be a framework, not a bare dylib.
media="$app/Contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$media/Versions/A/Resources"
cp "$bin/libMediaRemoteAdapter.dylib" "$media/Versions/A/MediaRemoteAdapter"
cp "$official/Contents/Frameworks/MediaRemoteAdapter.framework/Versions/A/Resources/Info.plist" "$media/Versions/A/Resources/"
ln -s A "$media/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$media/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$media/Resources"
media_id=@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter
install_name_tool -id "$media_id" "$media/Versions/A/MediaRemoteAdapter" 2>/dev/null
install_name_tool -change @rpath/libMediaRemoteAdapter.dylib "$media_id" "$app/Contents/MacOS/DockDoor" 2>/dev/null

/usr/bin/python3 -I "$here/bundle_metadata.py" "$official" "$here/.." "$app"

while read -r macho; do
    for rpath in ${(f)"$(otool -l "$macho" | awk '/LC_RPATH/{f=1} f&&/ path /{print $2; f=0}')"}; do
        [[ $rpath == /Volumes/* || $rpath == /Users/* || $rpath == /Library/Developer/* ]] && install_name_tool -delete_rpath "$rpath" "$macho" 2>/dev/null
    done
    true
done < <(print -l "$app/Contents/MacOS/DockDoor" "$media/Versions/A/MediaRemoteAdapter")

entitlements=$(mktemp -t dockdoor-entitlements)
sed 's/\$(PRODUCT_BUNDLE_IDENTIFIER)/com.oat1122.DockDoor/' "$here/../DockDoor/DockDoor.entitlements" > "$entitlements"
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
for part in "$sparkle"/XPCServices/*.xpc(N) "$sparkle/Autoupdate" "$sparkle/Updater.app" "$app/Contents/Frameworks/"*(N); do
    [[ -e $part ]] || continue
    codesign --force --sign "$identity" "$part" 2>/dev/null || { print -u2 "codesign failed for $part"; exit 1 }
done
codesign --force --sign "$identity" --entitlements "$entitlements" "$app"
rm -f "$entitlements"
codesign --verify --deep --strict "$app"
# The previous build stays usable until the new one is complete.
rm -rf "$final"
mv "$app" "$final"
rmdir "$here/dist/.partial"
print "Built $final"
