#!/bin/sh
set -eu

cd "$(dirname "$0")"
bundle="$PWD/build/Messenger Menu.app"
mkdir -p "$bundle/Contents/MacOS"

cp App/Info.plist "$bundle/Contents/Info.plist"
swiftc -target "$(uname -m)-apple-macos14.0" App/main.swift -o "$bundle/Contents/MacOS/MessengerMenu"
codesign --force --sign - "$bundle"
printf '%s\n' "$bundle"
