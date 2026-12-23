import Foundation

@main enum Check {
    static let host = "sample.example"
    static let ip = Location(ip:"203.0.113.1",region:"JP")
    static let other = Location(ip:"198.51.100.8",region:"SG")
    static let route = Route(node:"东京 03",rule:"Example")
    static func main() throws {
        if CommandLine.arguments.contains("--burst-regressions") { burstRegressions(); return }
        burstRegressions()
        try routing()
        try paths()
        try trace()
        detection()
        periodicDetection()
        try sampling()
        try state()
        try widget()
        if CommandLine.arguments.contains("--live") {
            do { try live() }
            catch { print("本机只读采样失败，未输出响应内容"); exit(1) }
        }
    }
    static func paths() throws {
        func path(_ name: String) -> String? {
            var buffer = [CChar](repeating:0,count:4096)
            guard !name.utf8.contains(0), delay_path(name,&buffer,4096) == 1 else { return nil }
            return String(cString:buffer)
        }
        for bad in ["",".","..","../configs","a/b","/\n","\\proxy","a\0b","a\rb",String(repeating:"x",count:1025)] {
            precondition(path(bad) == nil)
        }
        for name in ["東京 03 🇯🇵","?a=b#","%2f..%2F","x&url=bad","%","{abc}","多 字节+()"] {
            let url = URLComponents(string:path(name)!)!
            let parts = url.percentEncodedPath.split(separator:"/")
            precondition(url.host == "localhost" && parts.count == 3 && parts[0] == "proxies" && parts[2] == "delay")
            precondition(String(parts[1]).removingPercentEncoding == name)
            precondition(url.queryItems?.count == 2 && url.fragment == nil)
        }
        print("PASS delayPathAllowlist 10 rejected / 7 single segments")
    }

    static func trace() throws {
        let bad = ["not-a-domain","-foo.example","a..example","a_.example","b.example/a","a.example:443",
                   "user@host.example","a.example?b","a.example#frag","192.0.2.1","0xc0.0x00.0x02.0x01","a.\nexample"]
        for value in bad { precondition(domain(value) == nil) }
        precondition(domain(" Sample.EXAMPLE ") == host && domain("例子.测试") != nil)
        func parse(_ str: String) -> Location? { Location.parse(Data(str.utf8),for:host) }
        let good = "h=\(host)\nip=\(ip.ip)\n"
        precondition(parse(good+"loc=JP\n") == ip)
        precondition(parse(good)?.region == "" && parse(good+"loc=ZZ")?.region == "")
        precondition(parse("h=\(host)\nip=2001:db8::5")?.region == "")
        precondition(parse("h=a.example\nip=\(ip.ip)") == nil && parse("h=\(host)\nip=fake") == nil)
        precondition(parse(good+"h=\(host)") == nil && parse(good+"a="+String(repeating:"x",count:4096)) == nil)
        let json = #"{"id":"1","metadata":{"host":"sample.example","sourcePort":"4242","destinationIP":"","remoteDestination":"192.0.2.9"},"chains":["东京 03","组"],"download":20,"upload":30,"rule":"Example"}"#
        let c = try JSONDecoder().decode(Connection.self,from:Data(json.utf8))
        precondition(Probe.match([c],host:host,port:4242) == route && Probe.match([c],host:host,port:4241) == nil)
        precondition(Probe.match([c],host:"other.example",port:4242) == nil)
        var e = Evidence()
        let found = Finding(route:route,location:ip)
        e.record(found,for:host)
        precondition(e.resolve(host,node:nil) == .measured(ip))
        precondition(e.resolve("other.example",node:route.node) == .measured(ip))
        precondition(e.resolve(host,node:"Other").location == nil)
        e.record(Finding(route:route,location:other),for:"other.example")
        precondition(e.resolve(nil,node:route.node).label == "不确定")
        precondition(e.resolve(host,node:route.node) == .measured(ip))
        e.record(Finding(route:Route(node:direct,rule:"Match"),location:ip),for:host)
        precondition(e.resolve(host,node:direct) == .local && e.hosts[host]?.location == nil)
        for failed in [Finding(),Finding(location:ip),Finding(route:route,issue:"站点不支持检测")] {
            e = Evidence()
            e.record(failed,for:host)
            precondition(e.resolve(host,node:nil).label == "不确定")
        }
        print("PASS measured nodeReuse conflict ownDomainPriority directNoIP")
        var q = ProbeQueue()
        let names = [host,"b.example","c.example"]
        for name in names { q.enqueue(name); q.enqueue(name) }
        q.enqueue("removed.example")
        precondition(q.take(at:0,allowed:Set(names)) == Array(names.prefix(2)))
        precondition(q.take(at:1,allowed:Set(names)).isEmpty && !q.busy("removed.example"))
        q.finish(host)
        q.enqueue(host)
        precondition(q.take(at:2,allowed:Set(names)) == ["c.example"])
        q.finish("b.example")
        precondition(q.take(at:9.99,allowed:Set(names)).isEmpty)
        precondition(q.take(at:10,allowed:Set(names)) == [host])
        print("PASS traceValidation portMatch exactDomain direct mismatch unsupported failed missingLoc queue2 cooldown10")
    }

    static func detection() {
        let lines = (0..<6).map { n -> Line in
            let c = Connection(id:String(n),metadata:.init(host:"demo\(n).example",process:n == 5 ? "Other" : "Tool"),
                               download:1,upload:2,chains:[route.node])
            return Line(connection:c,speed:Pair(),age:0)
        }
        let seed = "trace.example"
        var d = Detection(initial:seed)
        let idle = SourcesForProbe(rows:lines,watches:[],focus:nil,detail:nil)
        precondition(d.take(idle,at:0) == [seed])
        d.finish(seed,result:Finding())
        precondition(d.take(idle,at:1).isEmpty)
        let watches = [Watch(id:.app("Tool")),Watch(id:.host("demo4.example"))]
        let scope = SourcesForProbe(rows:lines,watches:watches,focus:nil,detail:nil)
        for (i,h) in ["demo4.example","demo0.example","demo1.example","demo2.example"].enumerated() {
            precondition(d.take(scope,at:Double(i)+2) == [h])
            d.finish(h,result:Finding())
        }
        precondition(d.take(scope,at:10).isEmpty && d.take(scope,at:299).isEmpty)
        precondition(d.take(scope,at:300) == [seed])
        d.finish(seed,result:Finding(route:route,location:ip))
        precondition(d.take(scope,at:302).isEmpty)
        d.reset(nodes:[route.node],host:nil)
        precondition(d.take(scope,at:303).isEmpty && d.take(scope,at:310) == [seed])
        d.finish(seed,result:Finding(route:Route(node:"different",rule:"Other"),location:other))
        precondition(d.take(scope,at:312) == ["demo4.example"])
        d.finish("demo4.example",result:Finding(route:route,location:ip))
        precondition(d.take(scope,at:313).isEmpty)
        var more = Detection(initial:nil)
        let selected = SourcesForProbe(rows:lines,watches:[],focus:.item(.app("Other")),detail:nil)
        precondition(more.take(selected,at:0).isEmpty)
        let expanded = SourcesForProbe(rows:lines,watches:[],focus:nil,detail:lines[5])
        precondition(more.take(expanded,at:2) == ["demo5.example"])
        let local = Line(connection:Connection(id:"local",metadata:.init(host:seed,process:"Local"),
                                               download:1,upload:2,chains:[direct]),speed:Pair(),age:2)
        let lan = SourcesForProbe(rows:[local],watches:[Watch(id:.host(seed))],focus:nil,detail:local)
        var localOnly = Detection(initial:seed)
        precondition(localOnly.take(lan,at:0).isEmpty)
        print("PASS sources seedFirst watchFirst appLimit3 stopOnSuccess refresh300 manual scope directNoRequest")
    }

    static func periodicDetection() {
        let seed = "seed.example"
        let subject = Subject.app("Tool")
        let secondary = "other.example"
        func scope(_ node: String, added: Bool = false) -> SourcesForProbe {
            let rows = [host,secondary].map { name -> Line in
                let c = Connection(id:name,metadata:.init(host:name,process:"Tool"),download:0,upload:0,chains:[node])
                return Line(connection:c,speed:Pair(),age:0)
            }
            var watches = [Watch(id:subject)]
            if added { watches.append(Watch(id:.host(host))) }
            return SourcesForProbe(rows:rows,watches:watches,focus:nil,detail:nil)
        }
        var d = Detection(initial:seed)
        let node = route.node, source = scope(route.node)
        func displayed() -> Exit {
            d.checking(node,watch:subject) ? .pending : d.evidence.resolve(nil,node:node)
        }
        precondition(d.take(source,at:0) == [seed] && displayed() == .pending)
        d.finish(seed,result:Finding(route:route,location:ip))
        precondition(d.take(source,at:1).isEmpty && displayed() == .measured(ip))
        func failRound(_ t: Double, previous: Location) {
            for (i,name) in [seed,host,secondary].enumerated() {
                precondition(d.take(source,at:t+Double(i)) == [name])
                precondition(displayed() == .measured(previous))
                d.finish(name,result:Finding(route:route,issue:"模拟失败"))
            }
            precondition(d.take(source,at:t+3).isEmpty)
        }
        failRound(300,previous:ip)
        precondition(displayed() == .measured(ip))
        precondition(d.take(source,at:600) == [seed] && displayed() == .measured(ip))
        d.finish(seed,result:Finding(route:Route(node:"演示分流",rule:"Example"),location:other))
        precondition(d.evidence.resolve(nil,node:"演示分流") == .measured(other))
        precondition(d.take(source,at:601) == [host] && displayed() == .measured(ip))
        d.finish(host,result:Finding(route:route,location:other))
        precondition(d.take(source,at:602).isEmpty && displayed() == .measured(other))
        failRound(900,previous:other)
        precondition(displayed() == .measured(other))
        failRound(1200,previous:other)
        precondition(displayed().label == "不确定")
        precondition(d.take(source,at:1500) == [seed] && displayed() == .pending)
        d.finish(seed,result:Finding(route:route,location:ip))
        precondition(d.take(scope(node,added:true),at:1800) == [seed])
        precondition(displayed() == .measured(ip) && d.checking(node,host,watch:.host(host)))
        precondition(d.take(scope("演示切换"),at:1801).isEmpty && d.checking("演示切换",watch:subject))
        d.finish(seed,result:Finding(route:route,location:ip))
        d.reset(nodes:[node],host:nil)
        precondition(d.take(source,at:1810) == [seed] && displayed() == .pending)
        print("PASS periodic: quiet, all sources, grace, recovery, two missed rounds, add, switch, manual")
    }

    static func sampling() throws {
        var t = Traffic()
        func fixture(_ x: Double, _ y: Double) -> Sample {
            let a = Connection(id:"a",metadata:.init(host:host,process:"A",sourcePort:.number(22)),
                               download:x,upload:0,chains:["东京 03","组"],rule:"RuleSet",rulePayload:"example")
            let b = Connection(id:"b",metadata:.init(sniffHost:"b.example",processPath:"/Apps/B.app/Contents/Helpers/C.app/Contents/Example"),
                               download:y,upload:0,chains:["新加坡 09"])
            var probe = Connection(id:"p",metadata:.init(process:"ClashPulse"),download:99999999,upload:0,chains:[direct])
            probe.metadata.sourcePort = .number(31337)
            return Sample(downloadTotal:x+y,uploadTotal:y,connections:[a,b,probe])
        }
        t.sample(fixture(100,200),time:0)
        precondition(t.rows.count == 2 && t.history.points.isEmpty && t.apps.isEmpty)
        t.sample(fixture(2100,300),time:2.5)
        precondition(t.current?.total == Pair(down:840,up:40))
        precondition(t.order.first == "东京 03" && t.apps["A"]?.total == 2000 && t.apps["B"]?.total == 100)
        precondition(t.current?.value(.item(.host(host))).down == 800 && t.current?.leaders.first?.app == "A")
        t.sample(fixture(2200,9999),time:5)
        precondition(t.order.first == "东京 03" && t.rows[0].age == 5)
        t.sample(fixture(2250,19999),time:12.5)
        precondition(t.order.first == "新加坡 09")
        t.sample(nil,time:14.5)
        precondition(!t.online && t.current == nil && t.history.points.count == 3)
        t.sample(fixture(999999,999999),time:16.5)
        precondition(t.online && t.current == nil)
        t.sample(fixture(1000001,999999),time:18.5)
        precondition(t.current?.total.down == 1 && t.history.points[2].segment != t.history.points[3].segment)
        t.sample(fixture(0,0),time:20.5)
        precondition(t.current == nil)
        t.sample(fixture(1,1),time:22.5,ports:[22])
        precondition(t.rows.count == 1 && t.closed.first?.connection.process == "A")
        for i in 1...170 { t.sample(fixture(Double(i),1),time:22.5+Double(i)*2) }
        precondition(t.history.points.count == 151 && t.history.ceiling == 100*kilobyte)
        t.sample(nil,time:700)
        precondition(t.history.points.isEmpty)
        let data = #"{"rules":[{"proxy":"REJECT","extra":{"hitCount":5}},{"proxy":"REJECT-DROP","extra":{"hitCount":9}},{"proxy":"DIRECT","extra":{"hitCount":30}}]}"#
        let rules = try JSONDecoder().decode(Rules.self,from:Data(data.utf8))
        precondition(rules.hits == 14)
        t.hits(10); t.hits(rules.hits); precondition(t.rejected == 4)
        let missing = try JSONDecoder().decode(Rules.self,from:Data(#"{"rules":[{"proxy":"REJECT"}]}"#.utf8))
        t.hits(missing.hits); precondition(t.rejected == nil)
        precondition(Region.code("🇯🇵 新加坡") == "JP" && Region.code("新加坡 09") == "SG" && Region.code("示例") == "")
        print("PASS counterDelta irregularInterval sessionBytes selfExclusion stable10 reconnectNoSpike history300 rulesMissing")
    }

    static func state() throws {
        var watch = Watch(id:.host(host))
        watch.update([.measured(ip)])
        watch.update([.measured(ip)])
        precondition(watch.change == nil)
        watch.update([.unknown("失败")])
        precondition(watch.last == [ip] && watch.change == nil)
        watch.update([.measured(other)])
        precondition(watch.change == ip && watch.last == [other])
        watch.update([.measured(other)])
        let store = WatchFile(url:URL(fileURLWithPath:".build/mock-watch-\(UUID().uuidString).plist"))
        defer { try? FileManager.default.removeItem(at:store.url) }
        try store.save([watch])
        let restored = store.load()
        precondition(restored.count == 1 && restored[0].change == ip)
        let props = try FileManager.default.attributesOfItem(atPath:store.url.path)
        precondition((props[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let data = try Data(contentsOf:store.url)
        let root = try PropertyListSerialization.propertyList(from:data,format:nil) as! [[String:Any]]
        precondition(Set(root[0].keys) == ["id","last","change"])
        watch.update([.measured(Location(ip:"198.51.100.12",region:"SG"))])
        precondition(watch.change == other)
        print("PASS sameIp unknown countryChange sameCountry reopen watchSchema0600")
    }

    static func live() throws {
        var traffic = Traffic()
        let a = try Sample.fetch()
        let start = uptime()
        traffic.sample(a,time:start)
        Thread.sleep(forTimeInterval:2)
        let b = try Sample.fetch()
        let end = uptime()
        traffic.sample(b,time:end)
        guard let measured = traffic.current?.total else { throw URLError(.badServerResponse) }
        let bytes = Pair(down:b.downloadTotal-a.downloadTotal,up:b.uploadTotal-a.uploadTotal)
        let errors = [abs(measured.down*(end-start)-bytes.down)/max(1,bytes.down),
                      abs(measured.up*(end-start)-bytes.up)/max(1,bytes.up)]
        guard errors.allSatisfy({ $0 <= 0.05 }) else { throw URLError(.badServerResponse) }
        var ledger = Ledger()
        let day = Date(timeIntervalSince1970:12*3600)
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:0)!
        _ = ledger.update(a,at:day,calendar:calendar)
        let usage = ledger.update(b,at:day.addingTimeInterval(end-start),calendar:calendar)
        guard usage.total == bytes.total else { throw URLError(.cannotParseResponse) }
        print("PASS live widget sum delta error 0 bytes")
        let rules = try Buffer().decode(Rules.self,read_rules)
        print(String(format:"PASS live GET x2 %.3fs delta error %.5f%% / %.5f%%",end-start,errors[0]*100,errors[1]*100))
        print("PASS live rules, rejection counters available:",rules.hits != nil)
    }
}
