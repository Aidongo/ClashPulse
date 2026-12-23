import Foundation

extension Check {
    static func routing() throws {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:0)!
        let day = Date(timeIntervalSince1970:1_700_006_400)
        let node = "东京 03", otherNode = "东京 07"
        func c(_ host: String = "api.example.com",_ node: String = "东京 03",id: String = "one",bytes: Double = 10) -> Connection {
            Connection(id:id,metadata:.init(host:host,process:"Example"),download:bytes,upload:0,chains:[node])
        }
        var group = Watch(id:.group("sample"),groupName:"示例组",members:[.host("example.com"),.app("Example")],expected:.node(node),reference:[ip])
        precondition(group.matches(c()) && group.matches(c("deep.api.example.com")))
        var hostOnly = group; hostOnly.members = [.host("example.com")]
        var foreign = c("notexample.com"); foreign.metadata.process = "Other"
        precondition(!hostOnly.matches(foreign) && !hostOnly.matches(c("example.com.invalid")))
        precondition(!Subject.host("example.com").matches(c()) && Subject.host("example.com").matches(c("example.com")))
        let duplicate = Watch(id:.group("second"),groupName:"另一组",members:[.app("Example")])
        precondition(group.matches(c()) && duplicate.matches(c()))
        precondition(normalizedIP("2001:0db8:0:0:0:0:0:1") == normalizedIP("2001:db8::1"))
        for invalid in ["", "1.2.3", "256.0.0.1", "2001:db8::zz", "::1%en0", " 192.0.2.1", "192.0.2.1\0"] {
            precondition(normalizedIP(invalid) == nil)
        }
        print("PASS A3 A4 groups domain-boundary subdomain multi-membership exact-watch IPv4 IPv6 invalid")

        var usage = NodeUsage()
        func record(_ dayOffset: Int,_ count: Int,_ named: String = "东京 03") {
            for minute in 0..<count {
                usage.record(nodes:[named],at:day.addingTimeInterval(Double(dayOffset*86400+minute*60)),calendar:calendar)
            }
        }
        record(0,59); precondition(usage.recommendation == nil)
        record(0,60); precondition(usage.recommendation == nil)
        record(1,1); precondition(usage.recommendation?.node == node)
        let positive = try PropertyListDecoder().decode(NodeUsage.self,from:PropertyListEncoder().encode(usage))
        precondition(positive.recommendation?.node == node && positive.recommendation?.share == 1)
        usage = NodeUsage(); record(0,30); record(1,18); record(1,12,otherNode)
        precondition(usage.minutes.count == 60 && usage.recommendation?.share == 0.8)
        record(1,13,otherNode); precondition(usage.recommendation == nil)
        let encoded = try PropertyListEncoder().encode(usage)
        let stored = try PropertyListSerialization.propertyList(from:encoded,format:nil) as! [String:Any]
        precondition(stored["minutes"] == nil && stored["counts"] != nil)
        var restored = try PropertyListDecoder().decode(NodeUsage.self,from:encoded)
        precondition(restored.recommendation == nil)
        restored.record(nodes:[otherNode],at:day.addingTimeInterval(86400+12*60),calendar:calendar)
        precondition(restored.recommendation == nil)
        usage.prune(at:day.addingTimeInterval(8*86400),calendar:calendar)
        precondition(usage.minutes.isEmpty && group.expected == .node(node))
        print("PASS A5 59/60 minutes one/two dates exact80 below80 duplicate-minute seven-day-prune no-auto-baseline")

        let right = ActualExit(node:node,location:ip), wrong = ActualExit(node:otherNode,location:ip)
        func judge(_ actual: [ActualExit],_ online: Bool = true,_ nodes: Set<String>? = nil) -> RouteResult {
            RouteJudge.judge(group,actual:actual,online:online,nodes:nodes)
        }
        precondition(judge([right]).status == .same && judge([wrong]).status == .wrong)
        precondition(judge([ActualExit(node:node,location:other)]).status == .ipChanged)
        precondition(judge([]).status == .idle && judge([right],false).status == .unavailable)
        precondition(judge([right],true,[otherNode]).status == .missing)
        precondition(judge([right,wrong]).wrong == [wrong])
        precondition(judge([ActualExit(node:"REJECT",location:nil)]).status == .idle)
        group.expected = .node(direct)
        precondition(judge([ActualExit(node:direct,location:nil)]).status == .same)
        group.expected = .ip(ip.ip)
        precondition(judge([ActualExit(node:node,location:nil)]).status == .unverified)
        precondition(judge([ActualExit(node:direct,location:nil)]).status == .wrong)
        group.expected = .ip("2001:db8::1")
        precondition(judge([ActualExit(node:node,location:Location(ip:"2001:0db8::1",region:"JP"))]).status == .same)
        group.expected = nil; precondition(judge([wrong]).status == .same)
        group.expected = .node(node)
        print("PASS A6 six statuses same-country-different-node multiple-exits missing-node blocked direct canonical-IP")

        var flow = FlowMeter()
        precondition(flow.update([c(bytes:1000)]).isEmpty)
        precondition(flow.update([c(bytes:1000)]).isEmpty)
        precondition(flow.update([c(bytes:1001)]).count == 1)
        precondition(flow.update([c(bytes:1001),c(node,id:"new",bytes:1)]).count == 1)
        precondition(flow.update([c("x.example","REJECT",bytes:2000)]).isEmpty)
        precondition(flow.update(nil).isEmpty && flow.update([c(bytes:9000)]).isEmpty)
        var own = c(bytes:9001); own.metadata.sourcePort = .number(22)
        precondition(flow.update([own],excludingPorts:[22]).isEmpty)
        print("PASS A8 new-byte-only initial-baseline idle-old-connection new-connection reject offline-reset")

        var engine = RouteMonitor()
        let base = group
        func tick(_ time: Double,_ named: String?,watch: Watch? = nil,probes: [Measurement] = [],online: Bool = true,nodes: Set<String>? = nil) {
            let watch = watch ?? base
            let rows = named.map { [c("api.example.com",$0)] } ?? []
            engine.update(watches:[watch],flows:rows,online:online,nodes:nodes,measurements:probes,
                          locations:["one":ip],time:time,date:day.addingTimeInterval(time),calendar:calendar)
        }
        func notices(_ time: Double,_ watches: [Watch]? = nil) -> [RouteNotice] {
            engine.takeNotices(at:time,date:day.addingTimeInterval(time),watches:watches ?? [base])
        }
        tick(0,otherNode); precondition(notices(10).isEmpty)
        tick(10,node); precondition(notices(20).isEmpty)
        engine = RouteMonitor()
        tick(0,otherNode); tick(10,otherNode)
        precondition(engine.results[base.id]?.since == 0 && notices(19).isEmpty && notices(20).count == 1)
        tick(30,otherNode); tick(40,otherNode); precondition(notices(60).isEmpty)
        tick(60,node); tick(179,node); precondition(engine.withdrawn.isEmpty)
        tick(180,node); precondition(engine.withdrawn == [base.linkToken])
        tick(190,otherNode); tick(200,otherNode); precondition(notices(220).isEmpty)
        tick(210,node); tick(330,node); tick(1820,otherNode); tick(1830,otherNode)
        precondition(notices(1840).count == 1)
        engine = RouteMonitor(); engine.settle(at:0)
        tick(0,otherNode); tick(10,otherNode); tick(29,node); precondition(notices(40).isEmpty)
        engine = RouteMonitor(); engine.settle(at:0)
        tick(0,otherNode); tick(30,otherNode); precondition(notices(40).count == 1)
        engine = RouteMonitor(); tick(0,otherNode); tick(61,otherNode); precondition(notices(80).isEmpty)
        print("PASS A7 A8 A9 onset2-samples 60s-boundary transient-grace30 recovery120 cooldown1800 no-repeat")

        var byIP = base; byIP.expected = .ip(other.ip)
        let p0 = Measurement(source:"a.example",node:otherNode,location:ip,time:0)
        let p29 = Measurement(source:"b.example",node:otherNode,location:ip,time:29)
        let p30 = Measurement(source:"b.example",node:otherNode,location:ip,time:30)
        engine = RouteMonitor()
        tick(0,otherNode,watch:byIP,probes:[p0]); tick(29,otherNode,watch:byIP,probes:[p0,p29])
        precondition(notices(39,[byIP]).isEmpty)
        tick(40,otherNode,watch:byIP,probes:[p0,p30]); precondition(notices(50,[byIP]).count == 1)
        engine = RouteMonitor(); tick(0,otherNode,watch:byIP); tick(30,otherNode,watch:byIP)
        precondition(notices(50,[byIP]).isEmpty)
        var unknown = byIP; unknown.nodes = [node]
        engine = RouteMonitor()
        engine.update(watches:[unknown],flows:[c("api.example.com",otherNode)],online:true,nodes:nil,measurements:[],time:0,date:day,calendar:calendar)
        precondition(engine.results[unknown.id]?.status == .unverified && notices(10,[unknown]).count == 1)
        engine = RouteMonitor(); engine.settle(at:0)
        for t in [0.0,30] {
            engine.update(watches:[unknown],flows:[c("api.example.com",otherNode)],online:true,nodes:nil,measurements:[],time:t,date:day.addingTimeInterval(t),calendar:calendar)
        }
        precondition(notices(40,[unknown]).count == 1)
        engine = RouteMonitor(); engine.settle(at:0)
        for (t,n) in [(0.0,otherNode),(20.0,node),(30.0,node)] {
            engine.update(watches:[unknown],flows:[c("api.example.com",n)],online:true,nodes:nil,measurements:[],time:t,date:day.addingTimeInterval(t),calendar:calendar)
        }
        precondition(notices(40,[unknown]).isEmpty)
        print("PASS A8 IP 29/30-second different-source double-proof missing-proof unknown-node-change")

        var muted = base
        muted.mutedUntil = calendar.dateInterval(of:.day,for:day)!.end
        engine = RouteMonitor(); tick(0,otherNode,watch:muted); tick(10,otherNode,watch:muted)
        precondition(notices(20,[muted]).isEmpty && engine.results[muted.id]?.status == .wrong)
        // A new incident after local midnight uses an injected calendar, never a timer's wall clock.
        let midnight = muted.mutedUntil!, offset = midnight.timeIntervalSince(day)
        tick(offset,otherNode,watch:muted); tick(offset+10,otherNode,watch:muted)
        precondition(notices(offset+20,[muted]).count == 1)
        engine = RouteMonitor()
        var second = base; second = Watch(id:.group("second"),groupName:"第二组",members:base.members,expected:base.expected)
        for t in [0.0,10] {
            engine.update(watches:[base,second],flows:[c("api.example.com",otherNode)],online:true,nodes:nil,measurements:[],
                          time:t,date:day.addingTimeInterval(t),calendar:calendar)
        }
        precondition(notices(20,[base,second]).count == 2)
        engine.remove(base)
        precondition(engine.results[base.id] == nil && engine.records.usage[base.linkToken] == nil && engine.records.recent[base.linkToken] == nil)
        engine = RouteMonitor(); tick(0,otherNode); tick(10,otherNode)
        precondition(notices(20).count == 1)
        let retained = engine.records
        engine = RouteMonitor(); engine.records = retained
        tick(0,otherNode); tick(10,otherNode); precondition(notices(20).isEmpty)
        engine = RouteMonitor(); tick(0,otherNode); tick(10,otherNode); engine.settle(at:12)
        tick(20,node); precondition(notices(50).count == 1)
        engine = RouteMonitor(); tick(0,otherNode); tick(10,otherNode)
        for t in [21.0,31] {
            engine.update(watches:[second],flows:[c("api.example.com",otherNode)],online:true,nodes:nil,measurements:[],time:t,date:day.addingTimeInterval(t),calendar:calendar)
        }
        precondition(notices(40,[base,second]).count == 1 && notices(41,[base,second]).count == 1)
        print("PASS A9 A12 mute-one-group same-engine-midnight merge10-boundary restart-dedup confirmed-survives-settle delete-associated-records")

        for state in [LoginState.notFound,.notRegistered] {
            precondition(LoginPolicy.action(wanted:true,status:state) == .register)
            precondition(LoginPolicy.action(wanted:false,status:state) == .none)
        }
        precondition(LoginPolicy.action(wanted:true,status:.requiresApproval) == .none)
        precondition(LoginPolicy.action(wanted:true,status:.requiresApproval,userClick:true) == .settings)
        precondition(LoginPolicy.action(wanted:true,status:.enabled) == .none)
        for permission in [NoticePermission.notDetermined,.denied,.authorized] {
            precondition(NoticePolicy.send(status:permission) == (permission == .authorized))
            precondition(NoticePolicy.request(firstSetting:true,status:permission) == (permission == .notDetermined))
            precondition(!NoticePolicy.request(firstSetting:false,status:permission))
        }
        precondition(SamplingPolicy.current(dashboard:true,panel:false,groups:false,reduced:true,sleeping:false)?.connections == 2)
        precondition(SamplingPolicy.current(dashboard:false,panel:true,groups:true,reduced:false,sleeping:false)?.connections == 2)
        precondition(SamplingPolicy.current(dashboard:false,panel:false,groups:true,reduced:false,sleeping:false)?.connections == 10)
        precondition(SamplingPolicy.current(dashboard:false,panel:false,groups:true,reduced:true,sleeping:false)?.probes == 900)
        precondition(SamplingPolicy.current(dashboard:false,panel:false,groups:false,reduced:false,sleeping:false)?.probes == nil)
        precondition(SamplingPolicy.current(dashboard:true,panel:true,groups:true,reduced:false,sleeping:true) == nil)
        print("PASS A10 A11 A17 notification3 login4-state policy sleep/tolerance-schedule inputs")
        let compatibility = URL(fileURLWithPath:".build/compatibility")
        let regular = Watch(id:.host("legacy.example"),last:[ip],change:other,nodes:[node],expected:.node(node))
        try WatchFile(url:compatibility.appendingPathComponent("watches-3.1.plist")).save([regular,group])
        try WatchFile(url:compatibility.appendingPathComponent("regular-3.1.plist")).save([regular])
        precondition(WatchFile(url:compatibility.appendingPathComponent("watches-3.1.plist")).load().first?.change == other)
    }
}


extension Check {
    static func burstRegressions() {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:0)!
        let origin = Date(timeIntervalSince1970:1_700_006_400)
        let watch = Watch(id:.group("burst"),groupName:"突发测试",members:[.host("burst.example")],expected:.node("OK"))
        var failures = 0
        func result(_ good: Bool,_ name: String) {
            print((good ? "PASS" : "FAIL")+" A18 "+name)
            if !good { failures += 1 }
        }
        func step(_ engine: inout RouteMonitor,_ time: Double,_ node: String?,watch target: Watch? = nil,probes: [Measurement] = []) -> [RouteNotice] {
            let target = target ?? watch
            let flows = node.map { [Connection(id:"burst",metadata:.init(host:"burst.example",process:"Fixture"),download:1,upload:0,chains:[$0])] } ?? []
            engine.update(watches:[target],flows:flows,online:true,nodes:nil,measurements:probes,locations:["burst":ip],time:time,date:origin.addingTimeInterval(time),calendar:calendar)
            return engine.takeNotices(at:time,date:origin.addingTimeInterval(time),watches:[target])
        }
        for (label,kind) in [("wrong-idle alternating 10m",0),("two wrong then idle",1),("wrong-correct alternating 10m",2),("different wrong nodes 5m",3)] {
            var engine = RouteMonitor(), count = 0
            let limit = kind == 1 ? 100 : kind == 3 ? 300 : 600
            for t in stride(from:0,through:limit,by:10) {
                let node: String? = kind == 1 ? (t <= 10 ? "A" : nil) : t%20 == 0 ? "A" : kind == 0 ? nil : kind == 2 ? "OK" : "B"
                count += step(&engine,Double(t),node).count
            }
            result(count == 1,label)
        }
        var engine = RouteMonitor(), count = 0
        for t in [0.0,10,20] { count += step(&engine,t,"A").count }
        for t in stride(from:30,through:7190,by:10) { count += step(&engine,Double(t),t%30 == 0 ? "OK" : nil).count }
        for t in [7200.0,7210,7220] { count += step(&engine,t,"A").count }
        result(count == 2,"sparse correct recovery then wrong after 2h")
        for restore in [false,true] {
            engine = RouteMonitor(); count = 0
            for t in [0.0,10,20] { count += step(&engine,t,"A").count }
            if restore { let saved = engine.records; engine = RouteMonitor(); engine.records = saved }
            for t in [28820.0,28830,28840] { count += step(&engine,t,"A").count }
            result(count == 2,"8h idle expires incident"+(restore ? " across restart" : " in process"))
        }
        engine = RouteMonitor(); count = 0
        for t in [0.0,10,20] { count += step(&engine,t,"A").count }
        var escalation = [RouteNotice]()
        for t in [30.0,40,50] { escalation += step(&engine,t,direct) }
        result(count == 1 && escalation.count == 1 && escalation[0].result.wrong.contains(where:{$0.node == direct}),"proxy wrong escalates to direct once")
        var byIP = watch; byIP.expected = .ip(other.ip)
        let p0 = Measurement(source:"burst.example",node:"A",location:ip,time:0)
        let p30 = Measurement(source:"burst.example",node:"A",location:ip,time:30)
        engine = RouteMonitor(); count = 0
        for t in [0.0,10,30,40] { count += step(&engine,t,"A",watch:byIP,probes:t >= 30 ? [p0,p30] : [p0]).count }
        result(count == 1,"single available IP source confirms after 30s")

        // Confirmation is a historical fact; only these explicit choices cancel it.
        for action in 0..<4 {
            engine = RouteMonitor()
            _ = step(&engine,0,"A"); _ = step(&engine,10,"A")
            var edited = watch
            if action == 0 { edited.expected = .node("B") }
            if action == 1 { edited.reminders = false }
            if action == 2 { edited.mutedUntil = origin.addingTimeInterval(86400) }
            let allowed = action == 3 ? [] : [edited]
            result(engine.takeNotices(at:20,date:origin.addingTimeInterval(20),watches:allowed).isEmpty,"confirmed cancel explicit action \(action)")
        }
        engine = RouteMonitor()
        for t in [0.0,10,20] { _ = step(&engine,t,"A") }
        _ = step(&engine,1821,nil)
        result(engine.records.recent[watch.linkToken]?.end != nil && engine.withdrawn.isEmpty && engine.results[watch.id]?.wrong.isEmpty == false,"idle expiry keeps old notification and dim result")
        engine = RouteMonitor()
        for t in [0.0,10,20] { _ = step(&engine,t,"A") }
        _ = step(&engine,30,"OK"); _ = step(&engine,150,nil)
        var fresh = [RouteNotice]()
        for t in [160.0,170,180] { fresh += step(&engine,t,"B") }
        result(fresh.count == 1,"new exit after recovery bypasses per-exit cooldown")
        engine = RouteMonitor()
        for t in [0.0,10,20] { _ = step(&engine,t,"A") }
        _ = step(&engine,30,"OK"); _ = step(&engine,150,nil)
        fresh = []
        for t in [160.0,170,180] { fresh += step(&engine,t,"A") }
        result(fresh.isEmpty,"same exit within 30m stays silent")
        var verification = IPVerification()
        result(verification.next(p0,choices:["other.example"],at:29) == nil,"IP recheck waits 30s")
        result(verification.next(p0,choices:["other.example"],at:30) == "other.example","IP recheck prefers different source")
        verification.start(node:"A",source:"other.example",at:30)
        verification.finish(source:"other.example",node:"B",location:ip,at:31)
        result(verification.next(p0,choices:["other.example"],at:59) == nil && verification.next(p0,choices:["other.example"],at:61) == "burst.example","other source routed elsewhere falls back to proven source after 30s")
        verification.start(node:"A",source:"burst.example",at:61)
        verification.finish(source:"burst.example",node:nil,location:nil,at:62)
        result(verification.next(p0,choices:[],at:92) == "burst.example","second failure retries after 30s")
        verification.start(node:"A",source:"burst.example",at:92)
        verification.finish(source:"burst.example",node:nil,location:nil,at:93)
        result(verification.next(p0,choices:[],at:392) == nil && verification.next(p0,choices:[],at:393) == "burst.example","three failures back off 300s")
        var regular = verification
        regular.finish(source:"burst.example",node:nil,location:nil,at:301)
        result(regular.next(p0,choices:[],at:600) == nil && regular.next(p0,choices:[],at:601) == "burst.example","regular probe shares failed-recheck backoff")
        var periodicSuccess = verification
        periodicSuccess.finish(source:"burst.example",node:"A",location:ip,at:301)
        result(periodicSuccess.next(p0,choices:[],at:700) == nil,"regular successful proof completes pending recheck")
        engine = RouteMonitor(); count = 0
        let lateProof = Measurement(source:"burst.example",node:"A",location:ip,time:393)
        for t in [0.0,10,393,403] { count += step(&engine,t,"A",watch:byIP,probes:t >= 393 ? [p0,lateProof] : [p0]).count }
        result(count == 1,"successful retry after three failures still confirms original IP evidence")
        verification.start(node:"A",source:"burst.example",at:393)
        verification.finish(source:"burst.example",node:"A",location:ip,at:394)
        result(verification.next(p0,choices:[],at:700) == nil,"successful verification stops retrying")
        do {
            var gate = WriteGate(), actualWrites = 0
            for t in stride(from:0,through:600,by:2) {
                try gate.flush(["counter":t],name:"ledger",time:Double(t),immediate:false) { _ in actualWrites += 1 }
            }
            result(actualWrites == 11,"write gate 301 changes over 10m produce 11 writes")
            try gate.flush(["counter":600],name:"ledger",time:900,immediate:true) { _ in actualWrites += 1 }
            result(actualWrites == 11,"unchanged critical flush does not write")
            try gate.flush(["counter":601],name:"ledger",time:901,immediate:true) { _ in actualWrites += 1 }
            result(actualWrites == 12,"critical changed content flushes immediately")
            do { try gate.flush(["counter":602],name:"ledger",time:902,immediate:true) { _ in throw CocoaError(.fileWriteUnknown) } } catch {}
            try gate.flush(["counter":602],name:"ledger",time:902,immediate:true) { _ in actualWrites += 1 }
            result(actualWrites == 13,"failed write remains retryable")
        } catch { result(false,"write gate encoding") }
        var pruned = engine.records
        pruned.prune(at:origin.addingTimeInterval(3000),calendar:calendar)
        result(pruned.recent.values.allSatisfy { $0.notificationTimes?.isEmpty ?? true },"per-exit notification baseline retained only 30m")
        engine = RouteMonitor()
        for t in [0.0,10,20] { _ = step(&engine,t,"A") }
        var changed = watch; changed.expected = .node("NEW")
        engine.reset(changed,at:origin.addingTimeInterval(30))
        var afterEdit = [RouteNotice]()
        for t in [30.0,40,50] { afterEdit += step(&engine,t,"D",watch:changed) }
        result(afterEdit.count == 1,"changing baseline cannot revive previous announced incident")
        _ = step(&engine,60,"NEW",watch:changed); _ = step(&engine,180,"NEW",watch:changed)
        engine.reset(changed,at:origin.addingTimeInterval(190))
        result(engine.records.recent[changed.linkToken]?.end == origin.addingTimeInterval(180),"baseline edits do not extend retention of an already ended record")
        if failures > 0 { exit(1) }
    }
}
