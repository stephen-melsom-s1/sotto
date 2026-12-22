#!/bin/zsh
# Builds .build/Sotto.app with only the Command Line Tools, signed with the local certificate.
set -euo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/.build/Sotto.app"
IDENTITY="Sotto Local Signing"
# From the macOS 27 SDK on, SwiftUI's @State is a macro whose plugin only ships with Xcode.
SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"

[[ -d "$SDK" ]] || { echo "error: $SDK is missing; the app needs it (or Xcode) to build" >&2; exit 1; }

build=(swift build --package-path "$ROOT/App" -c release --product Sotto --sdk "$SDK" --scratch-path "$ROOT/.build/app")
"${build[@]}"
BIN="$("${build[@]}" --show-bin-path)/Sotto"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/App/AppIcon.icns" "$APP/Contents/Resources/"
cp "$BIN" "$APP/Contents/MacOS/Sotto"
cp "$ROOT/App/Info.plist" "$APP/Contents/Info.plist"
# A stable identity is what lets macOS remember permissions across rebuilds; ad-hoc signing doesn't have one.
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
