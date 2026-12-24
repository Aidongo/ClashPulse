#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
mkdir -p .build/Pulse.iconset
app=".build/ClashPulse.app"
extension="$app/Contents/PlugIns/PulseWidget.appex"
mkdir -p "$app/Contents/"{MacOS,Resources} "$extension/Contents/"{MacOS,Resources}
cp Resources/App.plist "$app/Contents/Info.plist"
cp Resources/Widget.plist "$extension/Contents/Info.plist"
shared=( -parse-as-library -target "$(uname -m)-apple-macosx14.0" Sources/Summary.swift Sources/Routing.swift Sources/Storage.swift Sources/Watches.swift Sources/Style.swift Sources/Identity.swift Sources/Connections.swift -import-objc-header Sources/Read.h )
xcrun clang -O2 -DWIDGET -c Sources/Read.c -o .build/WidgetRead.o
xcrun swiftc -j 2 -parse-as-library Tests/Render.swift -o .build/render
.build/render "$app/Contents/Resources/Pulse.icns"
cp "$app/Contents/Resources/Pulse.icns" "$extension/Contents/Resources/Pulse.icns"
xcrun clang -O2 -c Sources/Read.c -o .build/Read.o
xcrun swiftc -j 2 -O "${shared[@]}" -application-extension -D WIDGET -Xlinker -e -Xlinker _NSExtensionMain -Xlinker -u -Xlinker _main Sources/Card.swift .build/WidgetRead.o -lcurl Widget/Activity.swift Widget/Ledger.swift Widget/Widget.swift -o "$extension/Contents/MacOS/PulseWidget"
xcrun swiftc -j 2 -O "${shared[@]}" Sources/{App,Details,Dashboard,Model,Probe,Detection,Chart,Traffic,System,Groups,WatchNavigation,Rejections,Status}.swift Widget/{Activity,Ledger}.swift .build/Read.o -lcurl -o "$app/Contents/MacOS/ClashPulse"
codesign --force --sign - --entitlements Resources/Widget.entitlements "$extension"
codesign --force --sign - "$app"
# In-place rebuilds can leave the directory mtimes used by the icon cache unchanged.
touch "$extension"
touch "$app"
codesign --verify --strict --verbose=2 "$extension"
codesign --verify --strict --deep --verbose=2 "$app"
echo "构建完成 $app"
