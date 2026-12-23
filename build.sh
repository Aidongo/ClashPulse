#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
mkdir -p .build/Pulse.iconset
app=".build/ClashPulse.app"
extension="$app/Contents/PlugIns/PulseWidget.appex"
mkdir -p "$app/Contents/"{MacOS,Resources} "$extension/Contents/MacOS"
cp Resources/App.plist "$app/Contents/Info.plist"
cp Resources/Widget.plist "$extension/Contents/Info.plist"
shared=( -parse-as-library -target "$(uname -m)-apple-macosx14.0" Sources/Summary.swift Sources/Card.swift Sources/Dashboard.swift )
xcrun swiftc "${shared[@]}" Tests/Render.swift -o .build/render
.build/render
iconutil -c icns .build/Pulse.iconset -o "$app/Contents/Resources/Pulse.icns"
xcrun clang -c Sources/Read.c -o .build/Read.o
xcrun swiftc -O "${shared[@]}" -application-extension -D WIDGET -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -u -Xlinker _main -import-objc-header Sources/Read.h Sources/Connections.swift .build/Read.o -lcurl Widget/Activity.swift Widget/Widget.swift -o "$extension/Contents/MacOS/PulseWidget"
xcrun swiftc -O "${shared[@]}" -import-objc-header Sources/Read.h Sources/{App,Connections,Details,Model}.swift .build/Read.o -lcurl -o "$app/Contents/MacOS/ClashPulse"
codesign --force --sign - --entitlements Resources/Widget.entitlements "$extension"
codesign --force --sign - "$app"
codesign --verify --strict --deep --verbose=2 "$app"
echo "构建完成 $app"
