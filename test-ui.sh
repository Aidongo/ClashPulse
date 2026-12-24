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
xcrun swiftc -j 4 -D INTERACTION -parse-as-library -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Read.h Sources/{App,Card,Dashboard,Summary,Connections,Details,Model,Chart,Style,Identity,Probe,Watches,Detection,Traffic,Routing,Storage,System,Groups,WatchNavigation,Rejections,Status}.swift Widget/{Activity,Ledger}.swift Tests/{Demo,Behavior,Accessibility,Interaction,Menus,ThreeOne,ThreeTwo,ThreeThree}.swift .build/TestRead.o -lcurl \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$plist" -o "$binary"
"$binary" "$@"
if (( $# == 0 )); then
    "$binary" --status-loop
    "$binary" --runtime
    "$binary" --ax
    "$binary" --register-widget
    "$binary" --test-refresh
    "$binary" --test-menu
    "$binary" --test-quit
    python3 - <<'PY'
from pathlib import Path
import plistlib, shutil, subprocess
app = Path('.build/LocalRuntimeCheck.app')
contents = app/'Contents'
(contents/'MacOS').mkdir(parents=True,exist_ok=True)
info = plistlib.loads(Path('.build/Interaction.plist').read_bytes())
info['CFBundlePackageType'] = 'APPL'
(contents/'Info.plist').write_bytes(plistlib.dumps(info))
binary = contents/'MacOS/interaction'
shutil.copy2('.build/interaction',binary)
ls = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
subprocess.run(['codesign','--force','--sign','-',str(app)],check=True)
subprocess.run([ls,'-f',str(app)],check=True)
try:
    subprocess.run([str(binary),'--test-login-register'],check=True,timeout=15)
    subprocess.run([str(binary),'--test-update'],check=True,timeout=15)
finally:
    subprocess.run([str(binary),'--prepare-update'],timeout=10)
    subprocess.run([ls,'-u',str(app)],check=True)
    shutil.rmtree(app)
print('PASS local runtime test bundle and LaunchServices registration cleaned')
PY
fi
