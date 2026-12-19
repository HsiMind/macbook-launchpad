#!/bin/zsh
# Check pristine upstream and this checkout without installing or opening either app.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] || { echo "Full Xcode required at $DEVELOPER_DIR" >&2; exit 1; }
xcrun xcodebuild -version
xcrun swift --version
mkdir -p build
original=$(mktemp -d "$PWD/build/upstream.XXXXXX")
git archive 577fc3d16dce33da1c5025d78012b31674bb4aff | tar -xf - -C "$original"
for project in "$original" "$PWD"; do
  (
    cd "$project"
    if [[ "$project" == "$original" ]]; then
      name=Launchpad
    else
      name=Launch
      xcrun swift test
    fi
    zsh build.sh
    codesign --verify --strict "build/$name.app"
    lipo -verify_arch arm64 x86_64 "build/$name.app/Contents/MacOS/$name"
  )
done
