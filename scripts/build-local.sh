#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
app=build/Launch.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
echo "module MultitouchBridge { header \"$PWD/Sources/MultitouchBridge/include/MultitouchBridge.h\" export * }" >build/module.modulemap
clang -target arm64-apple-macos26.0 -O2 -I Sources/MultitouchBridge/include -c Sources/MultitouchBridge/MultitouchBridge.c -o build/bridge.o
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk -target arm64-apple-macos26.0 -swift-version 5 -O -whole-module-optimization -module-name Launchpad -I build Sources/Launchpad/*.swift build/bridge.o -framework Carbon -framework ServiceManagement -o "$app/MacOS/Launch"
cp LICENSE "$app/Resources/"
cp Resources/Info.plist "$app/"
swift scripts/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Resources/AppIcon.icns"
codesign --force --sign - build/Launch.app
codesign --verify --strict --verbose build/Launch.app
