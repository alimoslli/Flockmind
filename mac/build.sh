#!/bin/bash
# Builds Perch.app and Perch.zip for both kinds of Mac (Apple chips and Intel). Needs only Apple's command line tools.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build && mkdir -p build/Perch.app/Contents/MacOS build/Perch.app/Contents/Resources
swiftc -O -target arm64-apple-macos13 Sources/Perch/*.swift -o build/Perch-arm64
swiftc -O -target x86_64-apple-macos13 Sources/Perch/*.swift -o build/Perch-x86_64
lipo -create build/Perch-arm64 build/Perch-x86_64 -output build/Perch.app/Contents/MacOS/Perch
cp Info.plist build/Perch.app/Contents/Info.plist
cp Resources/control.html build/Perch.app/Contents/Resources/control.html
# The logo: the PNGs in Icon/ become one Mac icon file.
rm -rf build/Perch.iconset && cp -R Icon build/Perch.iconset
iconutil -c icns build/Perch.iconset -o build/Perch.app/Contents/Resources/Perch.icns
# Signed "ad hoc": enough to run, not yet Apple's stamp. The first open needs "Open Anyway" in System Settings.
codesign --force --deep --sign - build/Perch.app
(cd build && ditto -c -k --keepParent Perch.app Perch.zip)
echo "Built build/Perch.zip"
