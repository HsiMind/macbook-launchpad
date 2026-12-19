#!/bin/zsh
# Builds Launch.app as a universal (Apple Silicon + Intel) binary.
#   ./build.sh            build into build/Launch.app
#   ./build.sh --install  also copy it into /Applications and launch it
#   ./build.sh --dmg      also package build/Launch-<version>.dmg (+ a version-free copy)
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
APP=build/Launch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Launchpad" "$APP/Contents/MacOS/Launch"
cp LICENSE "$APP/Contents/Resources/LICENSE"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f build/AppIcon.icns || Resources/Launch.png -nt build/AppIcon.icns || scripts/make-icon.swift -nt build/AppIcon.icns ]]; then
    swift scripts/make-icon.swift build/AppIcon.iconset
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sign with Developer ID + hardened runtime when available (needed for notarization), else ad-hoc.
IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)
if [[ -n "$IDENTITY" ]]; then
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
else
    codesign --force --sign - "$APP"
fi
echo "Built $APP (signed: ${IDENTITY:-ad-hoc})"

case "${1:-}" in
--install)
    DEST=/Applications/Launch.app
    if [[ -e "$DEST" || -L "$DEST" ]]; then
        if [[ -L "$DEST" || "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$DEST/Contents/Info.plist" 2>/dev/null)" != com.hsimind.Launch ]]; then
            echo "Refusing to replace unrelated app at $DEST" >&2
            exit 1
        fi
        if pgrep -f '^/Applications/Launch[.]app/Contents/MacOS/Launch( |$)' >/dev/null; then
            echo "Quit Launch before installing the update." >&2
            exit 1
        fi
        rm -rf "$DEST"
    fi
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installed to $DEST"
    ;;
--dmg)
    VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
    DMG="build/Launch-$VERSION.dmg"
    STAGING=build/dmg
    rm -rf "$STAGING" "$DMG"
    mkdir -p "$STAGING"
    cp -R "$APP" "$STAGING/"
    ln -s /Applications "$STAGING/Applications"
    hdiutil create -volname "Launch" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
    rm -rf "$STAGING"
    if [[ -n "$IDENTITY" ]]; then
        codesign --force --timestamp --sign "$IDENTITY" "$DMG"
        # Notarize with credentials saved via: xcrun notarytool store-credentials notary ...
        if xcrun notarytool history --keychain-profile notary >/dev/null 2>&1; then
            xcrun notarytool submit "$DMG" --keychain-profile notary --wait
            xcrun stapler staple "$DMG"
        else
            echo "Skipping notarization: no 'notary' keychain profile (see README)."
        fi
    fi
    # Version-free copy so https://.../releases/latest/download/Launch.dmg always works
    cp "$DMG" build/Launch.dmg
    shasum -a 256 "$DMG"
    echo "Packaged $DMG"
    ;;
esac
