#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
app=build/Launch.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
echo "module MultitouchBridge { header \"$PWD/Sources/MultitouchBridge/include/MultitouchBridge.h\" export * }" >build/module.modulemap
clang -target arm64-apple-macos26.0 -O2 -I Sources/MultitouchBridge/include -c Sources/MultitouchBridge/MultitouchBridge.c -o build/bridge.o
mkdir -p build/compat
sed 's/@Entry var launchpadNamespace: Namespace.ID? = nil/private struct LPKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }\
    var launchpadNamespace: Namespace.ID? { get { self[LPKey.self] } set { self[LPKey.self] = newValue } }/' Sources/Launchpad/Arranging.swift >build/compat/Arranging.swift
setopt extendedglob
swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk -target arm64-apple-macos26.0 -swift-version 5 -O -whole-module-optimization -module-name Launchpad -I build Sources/Launchpad/*.swift~Sources/Launchpad/Arranging.swift build/compat/Arranging.swift build/bridge.o -framework Carbon -framework ServiceManagement -o "$app/MacOS/Launch"
cp LICENSE "$app/Resources/"
cp Resources/Info.plist "$app/"
swift scripts/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Resources/AppIcon.icns"
codesign --force --sign - build/Launch.app
codesign --verify --strict --verbose build/Launch.app
