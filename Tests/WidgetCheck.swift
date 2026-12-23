import Foundation

extension Check {
    static func quarterHours(_ day: DateInterval) {
        func time(_ seconds: Double) -> Date { day.start.addingTimeInterval(seconds) }
        func segment(_ start: Double,_ end: Double,_ bytes: Double) -> IntervalUsage {
            IntervalUsage(start:time(start),end:time(end),bytes:bytes)
        }
        func chart(_ samples: [IntervalUsage]) -> [DayUsage.Bucket] {
            let usage = DayUsage(day:day,intervals:samples,first:samples.first!.start,last:samples.last!.end)
            let buckets = usage.chartBuckets
            precondition(abs(buckets.reduce(0) { $0+$1.bytes }-usage.total) < 0.0001)
            precondition(buckets.last?.end == usage.last)
            return buckets
        }
        var ledger = Ledger()
        var samples = [IntervalUsage]()
        var sum = 0.0, previous = 600.0
        _ = ledger.update(Sample(downloadTotal:0,uploadTotal:0),at:time(previous))
        for t in [601.0,602,615,620,642,659] {
            let bytes = t == 602 ? 900.0 : 56.0
            sum += bytes
            samples.append(segment(previous,t,bytes))
            let latest = ledger.update(Sample(downloadTotal:sum,uploadTotal:0),at:time(t))
            precondition(latest.first == time(600) && latest.total == sum && latest.intervals.count == 1)
            previous = t
        }
        let frequent = chart(samples)
        precondition(frequent.count == 1 && frequent[0].covered == 59 && frequent[0].rate == sum/59)
        precondition(chart(ledger.intervals)[0].rate == frequent[0].rate)
        let long = chart([segment(450,3150,5400)])
        precondition(long.map(\.start) == [0,900,1800,2700].map(time))
        precondition(long.map(\.bytes) == [900,1800,1800,900] && long.allSatisfy { $0.rate == 2 })
        let tail = chart([segment(0,900,1800),segment(900,1019,119),segment(1019,1020,121)])
        precondition(tail.count == 1 && tail[0].covered == 1020 && tail[0].rate == 2)
        let threshold = chart([segment(0,900,900),segment(900,1200,600)])
        precondition(threshold.count == 2 && threshold.last!.rate == 2)
        let mixed = chart([segment(600,1200,600),segment(1350,1800,1200)])
        precondition(mixed[0].rate == 1 && mixed[1].covered == 750 && mixed[1].rate == 2)
        print("PASS chartBuckets refresh6 in 59s, 4 quarters flat, tail120, boundary300, coverage, compaction")
    }

    static func widget() throws {
        quarterHours(Calendar.current.dateInterval(of:.day,for:Date())!)
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:0)!
        let midnight = cal.startOfDay(for:Date())
        func time(_ seconds: Double) -> Date { midnight.addingTimeInterval(seconds) }
        func counters(_ d: Double,_ u: Double) -> Sample { Sample(downloadTotal:d,uploadTotal:u) }
        var ledger = Ledger()
        let first = ledger.update(counters(800,100),at:time(-300),calendar:cal)
        precondition(!first.complete && first.total == 0 && first.first == time(-300))
        let split = ledger.update(counters(1600,500),at:time(900),calendar:cal)
        precondition(split.complete && split.total == 900 && ledger.intervals.count == 2)
        precondition(ledger.intervals[0].bytes == 300 && split.intervals[0].rate == 1)
        let reset = ledger.update(counters(200,50),at:time(1500),calendar:cal)
        precondition(reset.total == 1150 && reset.intervals.last!.bytes == 250)
        let sleeping = ledger.update(nil,at:time(7500),calendar:cal)
        precondition(sleeping.total == reset.total && sleeping.last == time(1500))
        let resumed = ledger.update(counters(11200,1050),at:time(13500),calendar:cal)
        precondition(resumed.total == 13150 && resumed.intervals.last!.rate == 1)
        let repeatSample = ledger.update(counters(11200,1050),at:time(13500),calendar:cal)
        precondition(repeatSample.total == resumed.total && repeatSample.intervals.count == 3)
        let twoDays = ledger.update(counters(11200+172800,1050),at:time(13500+172800),calendar:cal)
        precondition(twoDays.total == 13500 && ledger.intervals.first?.start == time(86400))
        precondition(ledger.intervals.allSatisfy { $0.bytes >= 0 && $0.end > $0.start })
        print("PASS widgetLedger fresh midnight300:900 reset250 irregular sleep12000 duplicate keepTwoDays")

        let folder = URL(fileURLWithPath:".build/ledger-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:folder) }
        let store = LedgerStore(folder:folder)
        _ = try store.refresh(fetch:{ counters(10,20) },now:{time(100)})
        let reloaded = try LedgerStore(folder:folder).refresh(fetch:{ counters(45,35) },now:{time(320)})
        precondition(reloaded.1.total == 50)
        let bytes = try Data(contentsOf:folder.appendingPathComponent("usage.plist"))
        let dict = try PropertyListSerialization.propertyList(from:bytes,format:nil) as! [String:Any]
        precondition(Set(dict.keys) == ["timestamp","down","up","intervals"])
        let slices = dict["intervals"] as! [[String:Any]]
        precondition(Set(slices[0].keys) == ["start","end","bytes"])
        print("PASS ledgerStore reload numericSchema")

        let start = Calendar.current.startOfDay(for:Date())
        func oldTime(_ s: Double) -> Date { start.addingTimeInterval(s) }
        let oldUsage: [String:Any] = ["timestamp":oldTime(320),"down":45.0,"up":35.0,
            "intervals":[["start":oldTime(100),"end":oldTime(300),"bytes":40.0],
                         ["start":oldTime(300),"end":oldTime(320),"bytes":10.0]]]
        let fileURL = folder.appendingPathComponent("usage.plist")
        try PropertyListSerialization.data(fromPropertyList:oldUsage,format:.binary,options:0).write(to:fileURL)
        let migrated = try store.refresh(fetch:{ counters(75,55) },now:{oldTime(330)}).1
        precondition(migrated.first == oldTime(100) && migrated.total == 100 && migrated.intervals.count == 1)
        let reopened = try LedgerStore(folder:folder).refresh(fetch:{ nil },now:{oldTime(360)}).1
        precondition(reopened.total == 100 && reopened.first == migrated.first && reopened.last == oldTime(330))
        print("PASS legacy usage.plist baseline, merged total, earliest start, reopen")

        let conn = Connection(id:"app",metadata:.init(host:host,process:"Sample Tool"),download:1,upload:0,chains:[route.node])
        let local = Connection(id:"direct",metadata:.init(host:"direct.example",process:"Other"),download:0,upload:0,chains:[direct])
        let sample = Sample(downloadTotal:100,uploadTotal:20,connections:[conn,local])
        var watch = Watch(id:.app("Sample Tool"),last:[ip],change:other)
        let file = WatchFile(url:folder.appendingPathComponent("watches.plist"))
        try file.save([watch])
        let old = file.load()[0]
        precondition(old.nodes == nil && old.change == other)
        watch.record([(route.node,.measured(ip))])
        var otherWatch = Watch(id:.host("direct.example"))
        otherWatch.record([(direct,.local)])
        try file.save([watch,otherWatch])
        let persisted = file.load()
        let snap = Activity.snapshot(sample,day:split,watches:persisted)
        precondition(snap.items[0].codes == ["JP"] && snap.items[0].previous == "SG" && snap.items[1].codes == [direct])
        var changed = sample
        changed.connections![0].chains = ["Other"]
        let moved = Activity.snapshot(changed,day:split,watches:persisted)
        precondition(moved.items[0].codes == [""] && moved.items[0].previous == nil)
        let blank = Activity.snapshot(sample,day:split,watches:[])
        precondition(blank.items.isEmpty && blank.regions.count == 2 && blank.regions.last?.code == direct)
        for target in [Destination.refresh,.dashboard,.watch(watch.linkToken)] {
            precondition(Destination(target.url) == target)
            precondition(!target.url.absoluteString.contains(watch.id.name))
        }
        precondition(Destination.watch(watch.linkToken).focus(in:persisted) == .item(watch.id))
        precondition(Destination.watch(watch.linkToken).focus(in:[]) == nil)
        precondition(Destination.dashboard.focus(in:persisted) == nil)
        print("PASS legacyWatch exactNode nodeChange direct fallbackRegions dashboard watchLink refreshLink")
    }
}
