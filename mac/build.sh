#!/bin/bash
# Builds Flockmind.app (Flockmind.zip) for both kinds of Mac (Apple chips and Intel). Needs only Apple's command line tools.
# Signed builds keep the Mac permission across updates (see PERCH_SIGN_P12 below).
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build && mkdir -p build/Perch.app/Contents/MacOS build/Perch.app/Contents/Resources
# The checks first: a build never ships if Perch would say things wrong, or misjudge the plug-in's version.
swiftc Sources/Perch/Plain.swift Sources/Perch/PluginCheck.swift Tests/main.swift -o build/plain-checks && ./build/plain-checks
swiftc -O -target arm64-apple-macos13 Sources/Perch/*.swift -o build/Perch-arm64
swiftc -O -target x86_64-apple-macos13 Sources/Perch/*.swift -o build/Perch-x86_64
lipo -create build/Perch-arm64 build/Perch-x86_64 -output build/Perch.app/Contents/MacOS/Perch
cp Info.plist build/Perch.app/Contents/Info.plist
# Every build carries its own number, so Perch can tell when a newer one is out (the downloads page uses it too).
BUILD="${BUILD_NUMBER:-0}"
plutil -replace CFBundleVersion -string "$BUILD" build/Perch.app/Contents/Info.plist
plutil -replace CFBundleShortVersionString -string "1.1.$BUILD" build/Perch.app/Contents/Info.plist
# The Apple developer team this build trusts for updates (see docs/developer-account.md). Empty until there is one.
if [ -n "${PERCH_TEAM_ID:-}" ]; then plutil -replace PerchTeamID -string "$PERCH_TEAM_ID" build/Perch.app/Contents/Info.plist; fi
# The Claude Code plug-in version this build expects, so it can tell you when yours is behind (PluginCheck.swift).
PLUGIN_VERSION=$(sed -n 's/.*"version": *"\([0-9][0-9.]*\)".*/\1/p' ../plugin/.claude-plugin/plugin.json | head -1)
if [ -n "$PLUGIN_VERSION" ]; then plutil -replace PerchPluginVersion -string "$PLUGIN_VERSION" build/Perch.app/Contents/Info.plist; fi
cp Resources/control.html build/Perch.app/Contents/Resources/control.html
cp Resources/birds.js build/Perch.app/Contents/Resources/birds.js
# The logo: the PNGs in Icon/ become one Mac icon file.
rm -rf build/Perch.iconset && cp -R Icon build/Perch.iconset
iconutil -c icns build/Perch.iconset -o build/Perch.app/Contents/Resources/Perch.icns
# Three ways to sign, best first:
#  1. Apple's Developer ID (the APPLE_* secrets): signed, notarized by Apple and stapled, so anyone can open it with
#     no warning. See docs/developer-account.md.
#  2. Perch's own certificate (the PERCH_SIGN_P12 secret): every build has the same identity, so the Mac keeps
#     Perch's permission across updates. People see "unidentified developer" the first time.
#  3. "Ad hoc", for building on your own Mac.
if [ -n "${APPLE_DEVELOPER_ID_P12:-}" ] && [ -n "${APPLE_API_KEY_P8:-}" ]; then
  KEYCHAIN="$PWD/build/perch-devid.keychain-db"
  echo "$APPLE_DEVELOPER_ID_P12" | base64 --decode > build/devid.p12
  security create-keychain -p perch "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"
  security unlock-keychain -p perch "$KEYCHAIN"
  security import build/devid.p12 -k "$KEYCHAIN" -P "${APPLE_DEVELOPER_ID_PASSWORD:-}" -T /usr/bin/codesign
  security set-key-partition-list -S apple-tool:,apple: -s -k perch "$KEYCHAIN" >/dev/null
  rm -f build/devid.p12
  security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
  HASH=$(security find-identity -v -p codesigning "$KEYCHAIN" | awk '/Developer ID Application/ {print $2; exit}')
  codesign --force --deep --options runtime --timestamp --keychain "$KEYCHAIN" --sign "$HASH" build/Perch.app
  # Apple checks the app (notarization) and the ticket is stapled to it, so it opens offline with no warning.
  echo "$APPLE_API_KEY_P8" > build/notary.p8
  (cd build && ditto -c -k --keepParent Perch.app Perch-notarize.zip)
  xcrun notarytool submit build/Perch-notarize.zip --key build/notary.p8 --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER" --wait
  xcrun stapler staple build/Perch.app
  rm -f build/notary.p8 build/Perch-notarize.zip
  security delete-keychain "$KEYCHAIN"
elif [ -n "${PERCH_SIGN_P12:-}" ]; then
  KEYCHAIN="$PWD/build/perch-sign.keychain-db"
  echo "$PERCH_SIGN_P12" | base64 --decode > build/perch-sign.p12
  security create-keychain -p perch "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"
  security unlock-keychain -p perch "$KEYCHAIN"
  security import build/perch-sign.p12 -k "$KEYCHAIN" -P perch-signing -T /usr/bin/codesign
  security set-key-partition-list -S apple-tool:,apple: -s -k perch "$KEYCHAIN" >/dev/null
  rm -f build/perch-sign.p12
  security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
  HASH=$(security find-identity -p codesigning "$KEYCHAIN" | awk '/Perch Signing/ {print $2; exit}')
  if ! codesign --force --deep --keychain "$KEYCHAIN" --sign "$HASH" build/Perch.app; then
    # A certificate the build machine doesn't trust yet: trust it for code signing, then sign again.
    security find-certificate -c "Perch Signing" -p "$KEYCHAIN" > build/perch-sign.pem
    sudo security add-trusted-cert -d -r trustRoot -p codeSign -k /Library/Keychains/System.keychain build/perch-sign.pem
    codesign --force --deep --keychain "$KEYCHAIN" --sign "$HASH" build/Perch.app
  fi
  security delete-keychain "$KEYCHAIN"
else
  codesign --force --deep --sign - build/Perch.app
fi
codesign -dr - build/Perch.app 2>&1 | tail -1
# The app is Flockmind.app. Older copies update through the download named after them, so every release also carries
# the same signed app as Perch.zip (Perch.app, before build 75) and FlockAgents.zip (FlockAgents.app, builds 75 to 78);
# the new build then renames itself (Rename.swift).
(cd build && ditto -c -k --keepParent Perch.app Perch.zip)
for name in FlockAgents Flockmind; do
  rm -rf "build/$name.app" && ditto build/Perch.app "build/$name.app"
  (cd build && ditto -c -k --keepParent "$name.app" "$name.zip")
done
echo "Built build/Flockmind.zip (and Perch.zip and FlockAgents.zip for older copies)"
