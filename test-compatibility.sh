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

# Generate real e07d617 property lists, then open them with the current reader.
# Also check that build 10 can read the new optional URL fields.
old=.build/compatibility/build10
mkdir -p "$old"
for unit in Sources/{Summary,Connections,Probe,Watches,Detection,Traffic,Routing,Storage}.swift Widget/Ledger.swift; do
    git show "e07d617:$unit" > "$old/${unit##*/}"
done
cat > "$old/Upgrade.swift" <<'SWIFT'
import Foundation
@main enum Upgrade {
    static func main() throws {
        let store = LocalStore(folder:URL(fileURLWithPath:".build/compatibility/build10/data"))
        let file = WatchFile(url:store.folder.appendingPathComponent("watches.plist"))
        let node = "东京 03", first = Subject.host("legacy.example")
        let exit = Location(ip:"203.0.113.15",region:"JP")
        let single = Watch(id:first,last:[exit],change:exit,nodes:[node],expected:.ip(exit.ip),reminders:false)
        let group = Watch(id:.group("upgrade"),groupName:"升级",members:[first,.app("Fixture")],expected:.node(node),reference:[exit],reminders:true,mutedUntil:Date(timeIntervalSince1970:1900000000))
        let key = group.linkToken
        if CommandLine.arguments.contains("--write") {
            try file.save([single,group])
            let date = Date()
            var records = RouteRecords()
            records.usage[key,default:NodeUsage()].record(nodes:[node],at:date,calendar:.current)
            records.recent[key] = WrongRecord(start:date,expected:.node(node),actual:[ActualExit(node:direct)],activeNotified:true)
            try store.write(records,to:"records.plist")
            var ledger = Ledger()
            ledger.ledgerID = "fixture"
            _ = ledger.update(Sample(downloadTotal:10,uploadTotal:20),at:date.addingTimeInterval(-2))
            _ = ledger.update(Sample(downloadTotal:120,uploadTotal:65),at:date)
            try store.write(ledger,to:"usage.plist")
            return
        }
        let watches = file.load()
        precondition(watches.count == 2)
        let records = store.read("records.plist",as:RouteRecords.self)!
        let usage = store.read("usage.plist",as:Ledger.self)!
        precondition(usage.ledgerID == "fixture" && usage.intervals.map(\.down).reduce(0,+) == 110 && usage.intervals.map(\.up).reduce(0,+) == 45)
        precondition(records.usage[key] != nil && records.recent[key]?.activeNotified == true)
        let encoder = PropertyListEncoder()
        let original = try encoder.encode([single,group])
        let reopened = try encoder.encode(watches)
        precondition(original == reopened)
        #if CURRENT
        var updated = watches
        updated[1].previousTokens = [String(repeating:"a",count:32)]
        try file.save(updated)
        print("PASS B13 build10 -> build11 single, group, IP, node, reminders, mute, unseen change, records and ledger")
        #else
        print("PASS B13 build11 -> build10 optional token field ignored")
        #endif
    }
}
SWIFT
opts=( -j 2 -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Read.h .build/compatibility/Read.o -lcurl )
xcrun swiftc "${opts[@]}" "$old"/*.swift -o "$old/legacy"
xcrun swiftc "${opts[@]}" -D CURRENT Sources/{Summary,Connections,Probe,Watches,Detection,Traffic,Routing,Storage}.swift Widget/Ledger.swift "$old/Upgrade.swift" -o "$old/current"
"$old/legacy" --write
"$old/current"
"$old/legacy"

# Repeat the exact value and byte checks with the released build 12 writer.
previous=.build/compatibility/build12
mkdir -p "$previous"
for unit in Sources/{Summary,Connections,Probe,Watches,Detection,Traffic,Routing,Storage}.swift Widget/Ledger.swift; do
    git show "c0ffb82:$unit" > "$previous/${unit##*/}"
done
python3 - "$old/Upgrade.swift" "$previous/Upgrade.swift" <<'PYTHON'
import sys
from pathlib import Path
code=Path(sys.argv[1]).read_text().replace("build10","build12").replace("build11","build14")
code=code.replace("let original = try encoder.encode([single,group])", """var expected = [single,group]
        #if !CURRENT
        expected[1].previousTokens = [String(repeating:"a",count:32)]
        #endif
        let original = try encoder.encode(expected)""")
Path(sys.argv[2]).write_text(code.replace("field ignored","field preserved"))
PYTHON
xcrun swiftc "${opts[@]}" "$previous"/*.swift -o "$previous/legacy"
xcrun swiftc "${opts[@]}" -D CURRENT Sources/{Summary,Connections,Probe,Watches,Detection,Traffic,Routing,Storage}.swift Widget/Ledger.swift "$previous/Upgrade.swift" -o "$previous/current"
"$previous/legacy" --write
"$previous/current"
"$previous/legacy"
