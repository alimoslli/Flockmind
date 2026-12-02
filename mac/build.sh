#!/bin/bash
# Builds Perch.app and Perch.zip for both kinds of Mac (Apple chips and Intel). Needs only Apple's command line tools.
# Signed builds keep the Mac permission across updates (see PERCH_SIGN_P12 below).
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build && mkdir -p build/Perch.app/Contents/MacOS build/Perch.app/Contents/Resources
swiftc -O -target arm64-apple-macos13 Sources/Perch/*.swift -o build/Perch-arm64
swiftc -O -target x86_64-apple-macos13 Sources/Perch/*.swift -o build/Perch-x86_64
lipo -create build/Perch-arm64 build/Perch-x86_64 -output build/Perch.app/Contents/MacOS/Perch
cp Info.plist build/Perch.app/Contents/Info.plist
# Every build carries its own number, so Perch can tell when a newer one is out (the downloads page uses it too).
BUILD="${BUILD_NUMBER:-0}"
plutil -replace CFBundleVersion -string "$BUILD" build/Perch.app/Contents/Info.plist
plutil -replace CFBundleShortVersionString -string "1.1.$BUILD" build/Perch.app/Contents/Info.plist
cp Resources/control.html build/Perch.app/Contents/Resources/control.html
cp Resources/birds.js build/Perch.app/Contents/Resources/birds.js
# The logo: the PNGs in Icon/ become one Mac icon file.
rm -rf build/Perch.iconset && cp -R Icon build/Perch.iconset
iconutil -c icns build/Perch.iconset -o build/Perch.app/Contents/Resources/Perch.icns
# Signed with Perch's own certificate when the build has it (the PERCH_SIGN_P12 secret): every build then has the
# same identity, so the Mac keeps Perch's permission across updates. Without it, signed "ad hoc" as before.
if [ -n "${PERCH_SIGN_P12:-}" ]; then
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
(cd build && ditto -c -k --keepParent Perch.app Perch.zip)
echo "Built build/Perch.zip"
