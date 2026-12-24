import SwiftUI
import AppKit

@MainActor enum Astra {
    static let us = "🇺🇸 ✦ SOCKS5 203.0.113.18:8080"
    static let sg = "🇸🇬 新加坡 09"
    static let ip = Location(ip:"203.0.113.18",region:"US")
    static let app = Subject.group("example-chat")
    static let start = Calendar.current.startOfDay(for:Date())
    static let notice = RouteNotice(id:app,token:"sample",name:"ChatGPT",expected:.ip(ip.ip),
        result:RouteResult(status:.wrong,wrong:[ActualExit(node:sg,location:Demo.sg)]),reference:ip)

    static func line(_ app:String,_ target:String,_ rule:String = "Network(udp)") -> String {
        let process = app.isEmpty ? "" : "("+app+")"
        return "[UDP] 192.0.2.10:65006"+process+" --> "+target+":443 match "+rule+" using REJECT\n"
    }
    static func dashboard(_ state:String,marker:Int = 124) -> Monitor {
        let m = Demo.model("home")
        let wrong = ["wrong","idle","same-country","direct-wrong","two-wrong"].contains(state)
        let target = state == "same-country" ? "洛杉矶 02" : sg
        let location = state == "same-country" ? Location(ip:"203.0.113.19",region:"US") : Demo.sg
        let node = state == "direct-wrong" ? direct : wrong ? target : us
        let current = wrong ? location : ip
        let names = ["ChatGPT","WeChat","Claude","Safari","Music"]
        let links = ["api.example.com","msg.example.org","text.example.com","www.example.com","media.example.net"]
        m.watches = [
            Watch(id:app,groupName:"ChatGPT",members:[.app("ChatGPT"),.host("example.com"),.host("example.net")],
                  expected:state == "unset" ? nil : .ip(ip.ip),reference:[ip],reminders:true),
            Watch(id:.app("WeChat"),last:[Location(ip:"",region:direct)],nodes:[direct]),
            Watch(id:.app("Claude"),last:[ip],nodes:[us])
        ]
        m.system.fixture(permission:.authorized,login:true)
        m.traffic.icons = [:]; m.traffic.apps = [:]; m.traffic.rows = []
        m.traffic.order = [us,target]; m.catalog = Set(m.traffic.order)
        m.traffic.activeNodes = Set(m.traffic.order)
        m.delays = [us:48,target:72]
        m.evidence.hosts = [:]
        for (i,name) in names.enumerated() {
            let n = i == 0 ? node : i == 1 ? direct : i == 3 ? target : us
            m.evidence.hosts[links[i]] = Finding(route:Route(node:n,rule:"Match"),location:n == us ? ip : n == direct ? nil : location)
            let amount = [128.0,21,312,486,64][i]*megabyte
            let share = [1.0,0,1,0.9,0.3][i]
            m.traffic.apps[name] = Usage(proxy:amount*share,local:amount*(1-share))
            let c = Connection(id:String(i),metadata:.init(host:links[i],process:name),download:amount,upload:0,chains:[n])
            m.traffic.rows.append(Line(connection:c,speed:Pair(down:1024),age:10))
        }
        m.refreshGroups()
        let date = start.addingTimeInterval(5220)
        var flows = [m.traffic.rows[0].connection]
        if state == "two-wrong" {
            flows.append(Connection(id:"direct-fixture",metadata:.init(host:"direct.example.com",process:"ChatGPT"),download:1,upload:0,chains:[direct]))
        }
        m.routing.update(watches:m.watches,flows:flows,online:true,nodes:m.catalog,
            measurements:[],locations:node == direct ? [:] : ["0":current],time:300,date:date,calendar:.current)
        m.day = widget("evening").day
        m.day = DayUsage(day:m.day.day,intervals:[IntervalUsage(start:start,end:m.day.last,down:4.2*1024*megabyte,up:0.6*1024*megabyte)],first:start,last:m.day.last)
        for i in m.traffic.history.points.indices {
            var p = m.traffic.history.points[i]
            p.date = date.addingTimeInterval(Double(i-marker)*2)
            p.wrong = wrong && i >= marker ? [app] : []
            p.leaders = []
            func peak(_ center:Double,_ spread:Double) -> Double { exp(-pow((Double(i)-center)/spread,2)/2) }
            let noise = 0.045*sin(Double(i)*1.31)+0.028*cos(Double(i)*2.53)+0.055*sin(Double(i)*0.74)
            let first = 0.53+1.54*peak(19,5.5)+1.15*peak(45,4.3)+0.9*peak(63,3.8)
            let level = first+3.7*peak(94,9)+1.72*peak(129,9)+2.63*peak(150,7)+noise
            p.total = Pair(down:level*megabyte,up:i == 150 ? 420*kilobyte : (0.2+0.6*peak(52,4)+0.3*peak(100,6))*megabyte)
            p.values[.nodes([us])] = Pair(down:2.6*megabyte)
            p.values[.nodes([target])] = Pair(down:180*kilobyte)
            let down = i == 150 ? 180*kilobyte : (0.09+0.49*peak(45,4.3)+1.5*peak(129,4.0)+1.1*peak(138,3.7)+0.086*peak(150,5))*megabyte
            p.values[.item(app)] = Pair(down:down,up:12*kilobyte)
            p.shares[app] = [node:Share(down:down,count:1)]
            if state == "two-wrong" {
                p.shares[app] = [node:Share(down:down/2,count:1),direct:Share(down:down/2,count:1)]
            }
            m.traffic.history.points[i] = p
        }
        m.rate = m.traffic.current!.total
        if state != "home" { m.navigate(.item(app)) }
        switch state {
        case "idle": idle(m,1740)
        case "unknown-ip","unknown-ipv6":
            m.watches[0].expected = .ip(state == "unknown-ip" ? "198.51.100.127" : "2001:db8:1234:5678:90ab:cdef:1234:5678")
            m.watches[0].reference = nil
        case "recent":
            m.routing.records.recent[m.watches[0].linkToken] = WrongRecord(start:date,end:date.addingTimeInterval(140),expected:.ip(ip.ip),actual:notice.result.wrong)
        case "base": m.navigate(.baseline(app))
        case "members": m.previewMember = .host("example.net"); m.navigate(.members(app))
        case "add":
            m.watches = []; m.showAdd()
            m.candidateOrder = [Monitor.gptID,.app("Claude"),.app("Safari"),.host("www.example.com"),.app("WeChat")]
        case "blocked","empty","fallback":
            m.stream = RejectionStream { buffer,_ in buffer.connection(true); return {} }
            m.stream?.setOpen(true)
            if state == "blocked" {
                let rows = [("Safari","www.example.com",86,0),("ChatGPT","api.example.com",64,1),("Music","media.example.net",41,12),("Safari","ads.example.org",23,48),("WeChat","198.51.100.40",9,120),("Claude","203.0.113.77",4,180)]
                for (name,host,count,age) in rows {
                    let bytes = Data(String(repeating:line(name,host,count == 23 ? "RuleSet(广告)" : "Network(udp)"),count:count).utf8)
                    bytes.withUnsafeBytes { m.stream?.buffer?.feed($0,at:Date().addingTimeInterval(-Double(age))) }
                }
                m.traffic.rows = Demo.rows(118)
                m.traffic.closed = Demo.rows(200)
            } else if state == "fallback" {
                m.stream?.buffer?.connection(false)
                for n in [10,322] { m.receiveRules(Rules(rules:[.init(type:"Network",payload:"udp",proxy:"REJECT",extra:.init(hitCount:n))])) }
            }
            m.toggleDetails(.blocked)
        default: break
        }
        return m
    }
    static func idle(_ m:Monitor,_ seconds:Double) {
        m.traffic.rows = []
        m.routing.update(watches:m.watches,flows:[],online:true,nodes:m.catalog,measurements:[],time:300+seconds,date:start.addingTimeInterval(5220+seconds),calendar:.current)
        m.remember()
        m.traffic.now = 300+seconds
        m.traffic.history.advance(to:m.traffic.now)
        for delta in stride(from:max(2,seconds-300),through:seconds,by:2) {
            var point = Point(time:300+delta,segment:0,total:Pair())
            point.date = start.addingTimeInterval(5220+delta)
            if delta <= 1800 { point.wrong = [app]; point.incidentStarts[app] = start.addingTimeInterval(5220) }
            m.traffic.history.points.append(point)
        }
        m.rate = Pair()
    }
    static func widget(_ state:String) -> Activity {
        let night = state == "midnight"
        let last = start.addingTimeInterval(night ? 5400 : 82800)
        let intervals = (0..<48).compactMap { i -> IntervalUsage? in
            if state == "gap" && (20...30).contains(i) { return nil }
            if state == "fresh" && i < 47 { return nil }
            let t = last.addingTimeInterval(Double(i-48)*1800)
            let h = Double(i)
            func peak(_ x:Double,_ width:Double) -> Double { exp(-pow((h-x)/width,2)/2) }
            let rate = 3+2*sin(h*2.5)+33*peak(9,2)+80*peak(23,0.8)+48*peak(39,1.5)+56*peak(47,1)
            return IntervalUsage(start:t,end:t.addingTimeInterval(1800),down:rate*megabyte,up:0)
        }
        let day = Calendar.current.dateInterval(of:.day,for:last)!
        let today = intervals.filter { $0.start >= start }
        let scale = (night ? 440 : 2.4*1024)*megabyte/today.map(\.bytes).reduce(0,+)
        let history = intervals.map { IntervalUsage(start:$0.start,end:$0.end,down:$0.bytes*scale,up:0) }
        let usage = DayUsage(day:day,intervals:history.filter { $0.start >= start },first:today.first!.start,last:last,history:history)
        let compactWrong = state.hasPrefix("compact-wrong")
        let n = Int(state) ?? (state == "empty" ? 0 : compactWrong ? 6 : 3)
        let wrong = compactWrong || ["wrong","mono"].contains(state)
        let names = ["ChatGPT","WeChat","Claude","Safari","Music","OpenAI","Terminal"]
        let entries = (0..<n).map { i -> Activity.Item in
            let bad = wrong && i == 0
            let code = bad || i == 3 ? "SG" : i == 1 || i == 4 ? direct : "US"
            let unknown = state == "uncertain" && i == 0
            let name = names[i]
            var address = state == "ipv6" && i == 0 ? "2001:db8:1234:5678:90ab:cdef:1234:5678" : code == "US" ? ip.ip : Demo.sg.ip
            if bad {
                switch state {
                case "compact-wrong-v4","compact-wrong-long": address = "198.51.100.127"
                // Width fixture only. Every RFC 5737 prefix has a short octet.
                case "compact-wrong-15": address = [198,51,100,127].map { String(format:"%03d",$0) }.joined(separator:".")
                case "compact-wrong-v6": address = "2001:db8:1234:5678:90ab:cdef:1234:5678"
                default: break
                }
            }
            let title = bad && state == "compact-wrong-long" ? "ChatGPT 示例长名称演示" : AppDisplay.name(name,path:nil)
            return Activity.Item(name:title,application:true,icon:nil,codes:unknown ? [] : [code],
                previous:bad ? "US" : nil,id:Watch(id:.app(name)).linkToken,wrong:bad,inactive:state == "dim" && i == 0,
                ip:unknown || code == direct ? nil : address,app:i == 5 ? "ChatGPT" : name)
        }
        return Activity(day:usage,offline:state == "offline",items:entries,showIP:state != "hidden")
    }
}

extension Interaction {
    static func threeThree() throws {
        compactHeader14()
        try incidentHistory14()
        try logic33()
        try logs33()
        try captures33()
    }
    // Use Monitor.accept, the same flow meter, route evaluator and history as
    // the dashboard. The only synthetic inputs are the counters and clock.
    static func incidentHistory14() throws {
        let m = Astra.dashboard("home")
        m.traffic = Traffic()
        m.routing = RouteMonitor()
        m.watches[0].expected = .node(Astra.us)
        m.navigate(.item(Astra.app))
        let origin = Astra.start.addingTimeInterval(5220)
        func accept(_ seconds:Int) {
            let count = Double(min(seconds,4))*4096
            let row = Connection(id:"fixture",metadata:.init(host:"www.example.com",process:"ChatGPT"),
                                 download:count,upload:0,chains:[Astra.sg])
            m.accept(Sample(downloadTotal:count,uploadTotal:0,connections:[row]),
                     time:Double(seconds),date:origin.addingTimeInterval(Double(seconds)))
        }
        for t in stride(from:0,through:2106,by:2) {
            accept(t)
            guard t > 0 else { continue }
            let points = m.traffic.history.points
            check(points.last?.time == Double(t),"R14 expected new point")
            check(points.last?.wrong.contains(Astra.app) == (t <= 1804),"R14 first normal point after 1800s idle")
            if [1806,1926,2106].contains(t) {
                let red = points.filter { $0.wrong.contains(Astra.app) }
                check(points.count == 151 && red.count == max(0,(2106-t)/2),"R14 rolling five minute window")
                check(points.allSatisfy { $0.wrong.contains(Astra.app) == ($0.time <= 1804) },"R14 history preserves original colors")
                let name = t == 1806 ? "expired" : "expired-\(t-1806)s"
                print("PASS incidentHistory14",name,"red",red.count,"normal",points.count-red.count)
                for width in [720.0,1140] {
                    let size = CGSize(width:width,height:width == 720 ? 640 : 740)
                    try png(Dashboard(model:m),"3.3-"+(width == 720 ? "720-" : "")+name,size:size)
                }
            }
        }
        let before = m.traffic.history.points.count
        m.accept(nil,time:2107,date:origin.addingTimeInterval(2107))
        check(m.traffic.history.points.count <= before && m.traffic.history.points.last?.time == 2106,"R14 disconnect adds no sample")
    }

    static func compactHeader14() {
        let layout = Layout(width:720,height:640)
        let m = Astra.dashboard("home")
        let normal = m.headerGroups(layout).map(\.names)
        check(normal == [[Astra.us],[Astra.sg,direct],["REJECT"]],"R14 ordinary order")
        for state in ["wrong","direct-wrong","two-wrong"] {
            let m = Astra.dashboard(state)
            let order = m.headerGroups(layout).map(\.names)
            let wrong = m.routing.results[Astra.app]!.highlighted.map(\.node)
            check(!wrong.isEmpty && order[0] == [wrong[0]],"R14 first wrong independent")
            check(order.last == ["REJECT"] && order.flatMap { $0 }.sorted() == [Astra.us,Astra.sg,direct,"REJECT"].sorted(),"R14 no missing/duplicate exits")
            if state == "direct-wrong" { check(order[0] == [direct],"R14 direct visible") }
            if state == "two-wrong" { check(wrong.count == 2,"R14 two wrong exits") }
            m.navigate(.apps)
            check(m.headerGroups(layout).map(\.names) == order,"R14 unselect keeps order")
            m.navigate(.item(Astra.app))
            check(m.headerGroups(layout).map(\.names) == order,"R14 reselect keeps order")
            print("PASS compactHeader14",state,"first",wrong[0] == direct ? "direct" : "proxy","independent")
        }
    }

    static func logic33() throws {
        let fields = [("🇺🇸 ✦ SOCKS5 203.0.113.18:8080","US","美国"),("203.0.113.18","US","美国"),
                      ("[2001:db8::18]:8080","JP","日本"),("VMess 2001:db8::1","SG","新加坡"),
                      ("🇸🇬 新加坡 09","","新加坡 09"),("Trojan 192.0.2.1:1234","","Trojan"),("⚡️ VLESS","US","美国")]
        for (raw,region,result) in fields { check(ExitName.label(raw,region:region) == result,"C7 "+raw+" expected "+result) }
        let first = ActualExit(node:Astra.us,location:Astra.ip)
        let second = ActualExit(node:"美国",location:.init(ip:"203.0.113.29",region:"US"))
        let names = ExitName.labels([first,second])
        check(names[first.node] == "美国 ·18" && names[second.node] == "美国 ·29","C7 duplicate")
        let watch = Watch(id:.app("Fixture"),expected:.node(first.node))
        check(RouteJudge.judge(watch,actual:[second],online:true,nodes:nil).status == .wrong,"C7 raw identity")
        let encoded = try PropertyListEncoder().encode(watch)
        let reopened = try PropertyListDecoder().decode(Watch.self,from:encoded)
        check(reopened.expected == .node(first.node),"C7 original persisted")
        let copy = NoticeText([Astra.notice])
        check(copy.title == "ChatGPT 走错出口" && copy.body == "新加坡 09，应为美国","C4 copy")
        let same = RouteNotice(id:watch.id,token:"test",name:"Fixture",expected:.ip(Astra.ip.ip),result:.init(status:.wrong,wrong:[second]),reference:Astra.ip)
        check(NoticeText([same]).body == "203.0.113.29，应为203.0.113.18","C4 identical names")
        check(NoticeText([Astra.notice,same]).title == "ChatGPT、Fixture 走错出口" && NoticeText([Astra.notice,same]).body == "新加坡 09、美国","C4 combined")
        let m = Astra.dashboard("wrong")
        let date = Astra.start.addingTimeInterval(5220)
        let connection = m.traffic.rows[0].connection
        for time in [60.0,1740,1800,1801] {
            let m = Astra.dashboard("wrong")
            Astra.idle(m,time)
            let status = m.routing.results[Astra.app]!
            check(status.alert == (time <= 1800) && status.dim == (time > 1800),"C2 idle transition")
            let data = Activity.snapshot(.init(downloadTotal:0,uploadTotal:0),day:DayUsage(day:m.day.day,intervals:[],first:date,last:date.addingTimeInterval(time)),watches:m.watches,records:m.routing.records)
            check(data.items[0].wrong == status.alert && data.items[0].inactive == status.dim,"C2 app-widget parity")
        }
        let recovery = Astra.dashboard("wrong")
        var good = connection; good.chains = [Astra.us]
        for time in [2.0,121,122] {
            recovery.routing.update(watches:recovery.watches,flows:[good],online:true,nodes:nil,measurements:[],locations:[good.id:Astra.ip],time:300+time,date:date.addingTimeInterval(time),calendar:.current)
            check(recovery.routing.results[Astra.app]!.alert == (time < 122),"C2 correct 120s")
        }
        let edit = Astra.dashboard("base")
        check(edit.baselineOptions?.compactMap(\.value) == [.ip(Astra.ip.ip),.node(Astra.us),.node(Astra.sg),.node(direct)],"C5 order")
        edit.search = "美国"; check(edit.baselineOptions?.map(\.name) == ["美国"],"C5 country")
        edit.search = "203.0.113.999"; edit.submit()
        check(edit.watches[0].expected == .ip(Astra.ip.ip) && edit.baselineOptions!.isEmpty,"C5 invalid")
        edit.search = "2001:0db8::a"; edit.submit()
        check(edit.watches[0].expected == .ip("2001:db8::a"),"C5 return")
        let add = Astra.dashboard("add"); add.freezeCandidates()
        check(add.candidates.first?.id == Monitor.gptID && !add.candidateOrder.contains(.app("ChatGPT")),"C6 no duplicate ChatGPT")
        for state in ["evening","midnight","fresh","gap"] {
            let day = Astra.widget(state).day, slices = day.rolling
            check(slices.count == day.history.count && slices.last?.end == day.last,"C12 half hours")
            check(slices.allSatisfy { $0.end.timeIntervalSince($0.start) <= 1800 },"C12 max duration")
            check(abs(slices.filter { $0.start >= day.day.start }.map(\.bytes).reduce(0,+)-day.total) < 0.001,"C12 totals")
            check(slices.map(\.rate).max()! <= day.history.map(\.rate).max()!+0.00001,"C12 peak")
            check(zip(slices,slices.dropFirst()).contains { $0.end < $1.start } == (state == "gap"),"C12 gaps")
        }
        let app = Watch(id:.app("Safari"))
        let inactive = Activity.snapshot(.init(downloadTotal:0,uploadTotal:0),day:m.day,watches:[app])
        let path = Icons.lookup(inactive.items[0].app!)
        check(path != nil && Icons.load(path) === Icons.load(Icons.lookup("Safari")) && Icons.load(path) != nil,"C13 cached idle icons")
        if let claude = Icons.lookup("Claude") { check(Icons.lookup("Claude Code") == claude && Icons.load(claude) != nil,"C13 CLI") }
        let seven = (0..<7).map { Watch(id:.host("n\($0).example.com")) }
        var ordered = seven
        ordered[6].expected = .node(direct)
        ordered[6].route = SavedRoute(status:.wrong,actual:[first],wrong:[first])
        let limited = Activity.snapshot(nil,day:m.day,watches:ordered)
        check(limited.items.count == 6 && limited.items.first?.id == ordered.last?.linkToken && limited.items.last?.id == seven[4].linkToken,"C11 wrong sorted before truncation")
        check(Destination(Destination.add.url) == .add,"C11 add URL")
        let delegate = App(), menu = NSMenuItem()
        delegate.testWidgetRefresh(); runLoop(0.1)
        let reloads = delegate.widgetReloadCount
        check(delegate.monitor.system.preferences.widgetIP ?? true,"C11 default visible")
        delegate.toggleIP(menu)
        check(menu.state == .off && delegate.monitor.system.preferences.widgetIP == false && delegate.widgetReloadCount == reloads+1,"C11 hide requests exactly one reload")
        delegate.toggleIP(menu)
        check(menu.state == .on && delegate.monitor.system.preferences.widgetIP == true && delegate.widgetReloadCount == reloads+2,"C11 show requests exactly one reload")
        print("PASS C2 idle60/1740/1800/1801 recovery119/120, C4 copy, C5 baseline, C6 preset, C7 names and raw data, C11 add, C12 ledger, C13 inactive")
    }
    static func logs33() throws {
        let feed = RejectionBuffer()
        let raw = Astra.line("com.apple.Safari.SafeBrowsing.Service","www.example.com")
        let json = try JSONSerialization.data(withJSONObject:["payload":String(raw.dropLast()),"type":"info"])
        feed.feed(json.prefix(12)); feed.connection(true); feed.feed(json.dropFirst(12)+Data([10]))
        feed.feed(Data(raw.utf8))
        feed.feed(Data(raw.replacingOccurrences(of:"REJECT",with:"DIRECT").utf8))
        feed.feed(Data(repeating:65,count:65536)+Data(raw.utf8))
        feed.feed(Data([0xff,0x80])+Data(raw.utf8))
        feed.feed(Data(Astra.line("","ads.example.org","RuleSet(广告)").replacingOccurrences(of:"REJECT",with:"REJECT-DROP").utf8))
        feed.feed(Data(Astra.line("Music","media.example.net","DomainSuffix(example.net)").utf8))
        let rows = Rejection.Column.count.ordered(feed.snapshot().1,query:"",ascending:false)
        check(rows.count == 3 && rows[0].count == 2 && rows[0].name == "Safari" && rows[0].id.rule == "UDP","C9 parse")
        check(rows.contains { $0.id.app.isEmpty && $0.id.rule == "广告" } && rows.contains { $0.id.rule == "example.net" },"C9 rule")
        check(Rejection.Column.target.ordered(rows,query:"SAFARI",ascending:true).count == 1,"C9 search")
        for col in Rejection.Column.allCases {
            let filtered = col.ordered(rows,query:"example",ascending:true)
            check(filtered.count == 3,"C9 sort")
        }
        for i in 0..<550 { feed.feed(Data(Astra.line("","n\(i).example.com").utf8)) }
        let capped = feed.snapshot().1
        check(capped.count == 500 && capped.contains { $0.id.target == "n50.example.com:443" } && !capped.contains { $0.id.target == "n49.example.com:443" },"C9 memory cap")
        var starts = [Double](),stops = 0
        var finish:(()->Void)?
        let model = Monitor(source:{ nil })
        model.stream = RejectionStream { output,done in
            starts.append(uptime()); finish = done
            output.connection(true); output.feed(Data(raw.utf8))
            return { stops += 1 }
        }
        model.surface(dashboard:false,panel:true); model.start()
        check(starts.isEmpty,"C10 menu only")
        model.surface(dashboard:true,panel:false)
        let old = model.stream!.buffer!
        check(starts.count == 1 && old.snapshot().1.count == 1,"C9 stream opened")
        finish?(); runLoop(4.8); check(starts.count == 1,"C9 reconnect delay")
        runLoop(0.5); check(starts.count == 2 && starts[1]-starts[0] >= 5,"C9 reconnect")
        model.surface(dashboard:false,panel:false)
        check(stops == 1 && model.stream!.buffer == nil && old.snapshot().1.isEmpty,"C9 close releases memory")
        model.surface(dashboard:true,panel:false)
        model.sleeping = true; model.reschedule()
        check(stops == 2 && model.stream?.buffer == nil,"C10 sleep")
        model.sleeping = false; model.reschedule(); model.stop()
        check(stops == 3 && model.stream?.buffer == nil,"C10 exit")
        let clickModel = Astra.dashboard("wrong")
        let window = DashboardWindow(model:clickModel)
        window.isReleasedWhenClosed = false; window.makeKeyAndOrderFront(nil); runLoop(0.15)
        let host = window.contentView!.subviews.first as! DashboardHost
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.setContentSize(NSSize(width:1140,height:740))
        host.layoutSubtreeIfNeeded(); runLoop(0.1)
        let column = layoutFrames32(clickModel)["node:REJECT:column"]!
        let p = NSPoint(x:column.midX,y:host.bounds.height-column.midY)
        func event(_ type:NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],timestamp:uptime(),windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        let down = event(.leftMouseDown)
        NSApp.postEvent(event(.leftMouseUp),atStart:true)
        host.mouseDown(with:down)
        while let up = NSApp.nextEvent(matching:.leftMouseUp,until:Date(),inMode:.default,dequeue:true) { host.mouseUp(with:up) }
        runLoop(0.17)
        print("C9 native hit",column,clickModel.details,clickModel.detailTab)
        check(clickModel.details && clickModel.detailTab == .blocked,"C9 native dimmed header click")
        window.close()
        let fallback = Astra.dashboard("fallback")
        check(fallback.ruleRows.count == 1 && fallback.ruleRows[0].count == 312 && fallback.traffic.rejected == 312,"C9 fallback")
        print("PASS C9 C10 JSON/raw, search/sort, malformed + 64KiB, 500 retained, close/sleep/exit. Reconnect seconds",starts[1]-starts[0])
    }

    static func captures33() throws {
        func dashboard(_ m:Monitor,_ w:CGFloat,_ h:CGFloat) -> some View {
            ZStack(alignment:.topLeading) {
                Dashboard(model:m)
                HStack(spacing:8) {
                    ForEach([0xFF5F57,0xFEBC2E,0x28C840],id:\.self) { color in
                        Circle().fill(Color(hex:color)).frame(width:12,height:12)
                    }
                }.padding(18)
            }.frame(width:w,height:h)
        }
        for (number,state) in [(1,"home"),(2,"wrong"),(5,"blocked")] {
            let m = Astra.dashboard(state)
            let window = dashboard(m,1140,740).clipShape(RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(.white.opacity(0.16),lineWidth:0.5))
            try png(window.frame(width:1240,height:840).background(Color(hex:0x26282C)),"3.3-\(number)",size:.init(width:1240,height:840))
            try png(dashboard(m,720,640),"3.3-720-\(number)",size:.init(width:720,height:640))
            if state == "home" { try png(dashboard(m,1140,740),"3.3-readme",size:.init(width:1140,height:740)) }
        }
        let bg = LinearGradient(colors:[Color(hex:0x5A7194),Color(hex:0x454967),Color(hex:0x7B556D)],startPoint:.topLeading,endPoint:.bottomTrailing)
        let pages = ["add","unset","recent","base","members"]
        let titles = ["添加","没设基准","已设基准，走错过一次","改基准","改成员","通知"]
        let models = pages.map { Astra.dashboard($0) }
        let sheet = ZStack(alignment:.topLeading) {
            Color(hex:0x26282C)
            ForEach(0..<6,id:\.self) { index in
                VStack(spacing:8) {
                    Group {
                        if index < 5 { WatchPane(model:models[index]).background(Ink.bg) }
                        else { ZStack { bg; NotificationPreview(text:NoticeText([Astra.notice])).scaleEffect(0.81) } }
                    }.frame(width:372,height:250).clipShape(RoundedRectangle(cornerRadius:12))
                    Text(titles[index]).face(12)
                }.frame(width:372).offset(x:40+CGFloat(index%3)*394,y:36+CGFloat(index/3)*295)
            }
        }.buttonStyle(.plain)
        try png(sheet,"3.3-3",size:.init(width:1240,height:640))
        for state in pages+["empty","fallback","same-country","idle","unknown-ip","unknown-ipv6","direct-wrong","two-wrong"] {
            let m = Astra.dashboard(state)
            try png(dashboard(m,720,640),"3.3-720-"+state,size:.init(width:720,height:640))
            try png(dashboard(m,1140,740),"3.3-"+state,size:.init(width:1140,height:740))
        }
        for marker in [0,75,149] {
            for width in [1140.0,720] {
                let height = width == 720 ? 640.0 : 740.0
                let m = Astra.dashboard("wrong",marker:marker)
                try png(dashboard(m,width,height),"3.3-marker-\(marker)-\(Int(width))",size:.init(width:width,height:height))
            }
        }
        // A high earlier incident must not affect the lower later gradient.
        let split = Astra.dashboard("wrong")
        for i in split.traffic.history.points.indices {
            let first = (20..<52).contains(i)
            let second = (85..<122).contains(i)
            split.traffic.history.points[i].wrong = first || second ? [Astra.app] : []
            split.traffic.history.points[i].values[.item(Astra.app)] = Pair(down:(first ? 4.0 : second ? 0.8 : 0.0)*megabyte)
        }
        try png(dashboard(split,1140,740),"3.3-split-peaks",size:.init(width:1140,height:740))
        let idle = Astra.dashboard("wrong")
        Astra.idle(idle,60)
        try png(dashboard(idle,1140,740),"3.3-idle60",size:.init(width:1140,height:740))
        let menu = PulsePanel(model:idle,system:idle.system,open:{},quit:{})
        try png(menu,"3.3-menu",size:.init(width:320,height:320))
        let blank = Astra.dashboard("home")
        blank.traffic.rows = []; blank.traffic.icons = [:]
        blank.watches.append(Watch(id:.app("Claude Code")))
        try png(dashboard(blank,1140,740),"3.3-inactive",size:.init(width:1140,height:740))
        func tile(_ state:String) -> some View {
            var data = Astra.widget(state)
            if state == "cli" { data.items[0] = .init(name:"Claude Code",application:true,icon:nil,codes:["US"],previous:nil,id:"fixture",inactive:true,ip:Astra.ip.ip,app:"Claude Code") }
            let now = data.date.addingTimeInterval(state == "stale" ? 3601 : 0)
            return Card(data:data,mono:state == "mono",placeholder:state == "placeholder",now:now)
                .frame(width:344,height:344).background(Color(hex:0x17181B)).clipShape(RoundedRectangle(cornerRadius:34))
        }
        let states = ["1","3","4","6","7","wrong","compact-wrong","compact-wrong-v4","compact-wrong-15","compact-wrong-v6","compact-wrong-long","evening","midnight","hidden","offline","stale","uncertain","empty","mono","placeholder","ipv6","gap","fresh","dim","cli"]
        for state in states { try png(tile(state),"3.3-widget-"+state,size:.init(width:344,height:344)) }
        for (n,states,captions) in [(4,["evening","wrong","midnight"],["晚上","ChatGPT 走错","凌晨 1 点半：灰色是昨天，紫色是今天"]),
                                    (6,["6","hidden","offline"],["关注 4–6 项","隐藏 IP","Clash 未连接"])] {
            let gallery = HStack(spacing:24) {
                ForEach(0..<3,id:\.self) { i in
                    VStack(spacing:12) {
                        tile(states[i])
                        Text(captions[i]).face(13,.regular,Color(hex:0xD5D9E4))
                    }
                }
            }.padding(.top,44).frame(width:1200,height:470,alignment:.top).background(bg)
            try png(gallery,"3.3-\(n)",size:.init(width:1200,height:470))
        }
        for width in [720.0,1140] {
            let m = Astra.dashboard("home")
            let key = "node:"+Astra.us
            let maxIP = [198,51,100,188].map { String(format:"%03d",$0) }.joined(separator:".")
            for host in Array(m.evidence.hosts.keys) where m.evidence.hosts[host]?.route?.node == Astra.us {
                m.evidence.hosts[host]?.location = Location(ip:maxIP,region:"US")
            }
            let a = layoutFrames32(m,width:width,height:640)
            m.navigate(.item(Astra.app))
            let b = layoutFrames32(m,width:width,height:640)
            for group in m.headerGroups(Layout(width:width,height:640)) {
                let col = "node:"+group.names[0]+":column"
                check(a[col] != nil && a[col] == b[col],"C8 stable columns")
            }
            guard let address = a[key+":address:"+maxIP],let flag = a[key+":region:US"],
                  let title = a[key+":name"],let speed = a[key+":speed"] else {
                check(false,"C8 missing header values"); return
            }
            check(address.width >= (maxIP as NSString).size(withAttributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:11,weight:.regular)]).width,"C8 longest IPv4")
            check(title.maxX <= speed.minX && flag.maxX <= title.minX,"C8 name, flag and speed")
            print("C8 width",width,"name",title,"speed",speed,"address",address)
        }
        print("PASS C3 C8 C11 2x synthetic native captures")
    }
}
