#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
# Embed the host's language settings without creating a LaunchServices app or URL handler.
mkdir -p .build/acceptance
plist=.build/Interaction.plist
cp Resources/App.plist "$plist"
plutil -remove CFBundleURLTypes "$plist"
plutil -remove CFBundlePackageType "$plist"
plutil -replace CFBundleIdentifier -string local.Pulse.Interaction "$plist"
plutil -replace CFBundleExecutable -string interaction "$plist"
binary=.build/interaction
xcrun clang -c Sources/Read.c -o .build/TestRead.o
xcrun swiftc -j 4 -D INTERACTION -parse-as-library -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Read.h Sources/{App,Card,Dashboard,Summary,Connections,Details,Model,Chart,Style,Identity,Probe,Watches,Detection,Traffic}.swift Widget/{Activity,Ledger}.swift Tests/{Demo,Behavior,Accessibility,Interaction,Menus}.swift .build/TestRead.o -lcurl \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$plist" -o "$binary"
"$binary" "$@"
if (( $# == 0 )); then
    "$binary" --ax
    "$binary" --register-widget
    "$binary" --test-refresh
    "$binary" --test-menu
    "$binary" --test-quit
fi
