#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
mkdir -p .build/compatibility
if [[ ! -f .build/compatibility/watches-3.1.plist || ! -f .build/compatibility/regular-3.1.plist ]]; then ./test.sh; fi
python3 - <<'PY'
from pathlib import Path
import subprocess
folder=Path('.build/compatibility')
for name in ['Summary','Connections','Watches']:
    data=subprocess.run(['git','show','95eb5f470441cca8e146b312647a412a7cd2cba2:Sources/'+name+'.swift'],check=True,capture_output=True).stdout
    (folder/(name+'.swift')).write_bytes(data)
(folder/'LegacyReader.swift').write_text('''import Foundation
@main enum LegacyReader {
    static func main() {
        let grouped = WatchFile(url:URL(fileURLWithPath:".build/compatibility/watches-3.1.plist")).load()
        precondition(grouped.isEmpty)
        let regular = WatchFile(url:URL(fileURLWithPath:".build/compatibility/regular-3.1.plist")).load()
        precondition(regular.count == 1 && regular[0].change != nil)
        print("PASS A13 actual 3.0 reader: unknown group safely falls back empty; regular new fields preserve unseen change")
    }
}
''')
PY
xcrun clang -c Sources/Read.c -o .build/compatibility/Read.o
xcrun swiftc -j 2 -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Read.h .build/compatibility/{Summary,Connections,Watches,LegacyReader}.swift .build/compatibility/Read.o -lcurl -o .build/compatibility/reader
.build/compatibility/reader
