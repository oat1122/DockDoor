#!/bin/zsh
# Signs an app made by build-app.sh.
#
#   LocalBuild/sign-app.sh "path/to/DockDoor Taskbar.app"
#   SIGN_IDENTITY=... codesign identity to use in place of the local certificate; "-" signs ad hoc
#
# macOS ties Accessibility and Screen Recording to the signature. The local certificate gives every build
# the same one, so the permissions stay. It has its own keychain because codesign would otherwise ask for
# the login password for each part of the app.
set -euo pipefail

here=${0:A:h}
app=${1:?Usage: sign-app.sh APP}
store="$HOME/Library/Application Support/DockDoor Taskbar Signing"
keychain="$store/codesign.keychain-db"

if [[ -n ${SIGN_IDENTITY:-} ]]; then
    sign=(--force --sign "$SIGN_IDENTITY")
elif [[ -f $keychain ]]; then
    trap 'security lock-keychain "$keychain"' EXIT
    security unlock-keychain -p "$(<"$store/password")" "$keychain"
    identity=$(security find-identity -p codesigning "$keychain" | awk '/"DockDoor Taskbar Signing"/ {id = $2} END {print id}')
    [[ -n $identity ]] || { print -u2 "No signing certificate in $keychain"; exit 1 }
    sign=(--force --keychain "$keychain" --sign "$identity")
else
    print -u2 "No signing certificate: macOS will ask for the app's permissions again after this build."
    sign=(--force --sign -)
fi

entitlements=$(mktemp -t dockdoor-entitlements)
sed 's/\$(PRODUCT_BUNDLE_IDENTIFIER)/com.oat1122.DockDoor/' "$here/../DockDoor/DockDoor.entitlements" > "$entitlements"
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
for part in "$sparkle"/XPCServices/*.xpc(N) "$sparkle/Autoupdate" "$sparkle/Updater.app" "$app/Contents/Frameworks/"*(N); do
    [[ -e $part ]] || continue
    codesign "${sign[@]}" "$part" 2>/dev/null || { print -u2 "codesign failed for $part"; exit 1 }
done
codesign "${sign[@]}" --entitlements "$entitlements" "$app"
rm -f "$entitlements"
codesign --verify --deep --strict "$app"
