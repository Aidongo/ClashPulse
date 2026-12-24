import SwiftUI
import AppKit
import QuartzCore

@MainActor enum Demo32 {
    static func model(_ state: String) -> Monitor {
        let source = ["bad":"wrong","muted":"wrong","multiple":"multiple","unknown":"unverified","missing":"missing","idle":"idle"]
        let m = Demo31.model(source[state] ?? "same")
        let id = m.watches[0].id
        m.system.fixture(permission:.authorized,login:true)
        m.watches[0].members = [.app("Terminal"),.host("chat.example"),.host("files.example")]
        if !["missing","unknown"].contains(state) { m.watches[0].expected = ["add","item"].contains(state) ? nil : .ip(Demo.jp.ip) }
        if state == "bad" || state == "muted" {
            // The reference depicts one wrong exit. Keep the three-exit
            // scenario separate, including the direct connection.
            m.traffic.rows.removeAll { $0.connection.host == "files.example" }
            let flows = m.traffic.rows.map(\.connection)
            let locations = Dictionary(uniqueKeysWithValues:flows.map { ($0.id,Demo31.usIP) })
            m.routing.update(watches:m.watches,flows:flows,online:true,nodes:m.catalog,measurements:[],
                             locations:locations,time:302,date:m.day.last,calendar:.current)
            for i in m.traffic.history.points.indices {
                m.traffic.history.points[i].shares[id] = [Demo31.us:Share(down:180*kilobyte,count:5)]
            }
        }
        m.navigate(.item(id))
        switch state {
        case "add":
            m.watches.removeFirst()
            let demo = Connection(id:"mock-gpt",metadata:.init(host:"api.open.example",process:"ChatGPT"),download:42,upload:0,chains:[Demo.japan])
            m.traffic.rows.append(Line(connection:demo,speed:Pair(down:1),age:2))
            m.showAdd()
        case "base": m.page = .baseline(id)
        case "mem": m.page = .members(id)
        case "nodes": m.page = .baseline(id); m.search = "东京"
        case "join": m.page = .members(id); m.search = "new.example"
        case "denied": m.system.fixture(permission:.denied,login:true)
        case "login-off": m.system.fixture(permission:.authorized,login:false)
        case "muted": m.mute(m.watches[0].linkToken)
        case "undo": m.remove(id)
        case "single":
            m.navigate(.item(m.watches[1].id))
        case "browser":
            m.addMember(.app("Safari"),to:id)
        case "recent":
            m.routing.records.recent[m.watches[0].linkToken] = WrongRecord(start:Date().addingTimeInterval(-7200),end:Date().addingTimeInterval(-7000),expected:.ip(Demo.jp.ip),actual:[ActualExit(node:Demo31.us)])
        case "completely-unknown":
            m.watches.insert(Watch(id:.host("no-traffic.example")),at:0)
            m.navigate(.item(m.watches[0].id))
        case "recommended":
            var usage = NodeUsage()
            let start = Calendar.current.startOfDay(for:Date()).addingTimeInterval(-2*86400)
            for i in 0..<100 {
                let date = start.addingTimeInterval(Double(i*60+(i < 60 ? 0 : 86400)))
                usage.record(nodes:[i < 92 ? Demo31.us : Demo.japan],at:date,calendar:.current)
            }
            m.routing.records.usage[m.watches[0].linkToken] = usage
            m.navigate(.baseline(id))
        case "long":
            m.watches[0].groupName = String(repeating:"虚构长名称",count:8)
            m.watches[0].expected = .ip("2001:db8:1234:5678:90ab:cdef:1234:5678")
        default: break
        }
        return m
    }
}

extension Interaction {
    static func threeTwo() throws {
        try navigation32()
        try migration32()
        try baseline32()
        try refresh32()
        try layout32()
        try captures32()
        try placeholder32()
        print("PASS B1–B9 B11–B14 synthetic native controls, navigation, migration, persistence, refresh, layout, screenshots")
    }
    static func navigation32() throws {
        let folder = URL(fileURLWithPath:".build/navigation32-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:folder) }
        let file = WatchFile(url:folder.appendingPathComponent("watches.plist"))
        let m = Monitor(file:file,source:{nil})
        m.traffic.online = true
        let c = Connection(id:"gpt",metadata:.init(host:"api.service.example",process:"ChatGPT"),download:1000,upload:0,chains:[Demo.japan])
        m.traffic.rows = [Line(connection:c,speed:Pair(down:100),age:1)]
        m.evidence.hosts[c.host] = Finding(route:Route(node:Demo.japan,rule:"Match"),location:Demo.jp)
        var frames = [String:CGRect]()
        let root = Dashboard(model:m).coordinateSpace(name:"columns").onPreferenceChange(ColumnBounds.self) { frames = $0 }
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1140,height:740),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView:root); window.contentView = host
        window.makeKeyAndOrderFront(nil); runLoop(0.12)
        defer { window.close() }
        var clicks = 0
        func click(_ key: String,settle:Double = 0.45) {
            host.layoutSubtreeIfNeeded(); runLoop(0.04)
            guard let rect = frames[key] else { check(false,"B1 missing control "+key); return }
            let p = NSPoint(x:rect.midX,y:740-rect.midY)
            let down = NSEvent.mouseEvent(with:.leftMouseDown,location:p,modifierFlags:[],timestamp:uptime(),windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            let up = NSEvent.mouseEvent(with:.leftMouseUp,location:p,modifierFlags:[],timestamp:uptime(),windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            NSApp.postEvent(up,atStart:true); host.mouseDown(with:down)
            while let event = NSApp.nextEvent(matching:.leftMouseUp,until:Date(),inMode:.default,dequeue:true) { host.mouseUp(with:event) }
            clicks += 1; runLoop(settle)
        }
        click("action:add"); check(m.page == .add && m.cursor == 0,"B1 add page")
        check(m.candidates.first?.id == Monitor.gptID,"B1 GPT first")
        click("candidate:0"); let watch = m.watches[0]
        check(m.page == .item(watch.id) && watch.title == "ChatGPT","B1 added immediately at top")
        click("action:now")
        check(clicks == 3 && m.watches[0].expected == .ip(Demo.jp.ip),"B1 exactly three native clicks")
        let reopened = Monitor(file:file,source:{nil})
        check(reopened.watches[0].expected == .ip(Demo.jp.ip) && reopened.watches[0].members == Monitor.gptMembers,"B1 restart persists")
        check(reopened.system.preferences.askedNotifications && reopened.system.preferences.login,"B1 first expectation preferences")
        let id = watch.id
        click("action:base")
        check(m.page == .baseline(id),"B2 detail to baseline")
        check(m.baselineOptions?.contains(where:{$0.value == .node(direct)}) == true,"B2 direct in baseline list")
        click("option:直连",settle:0.09)
        check(m.watches[0].expected == .node(direct) && m.page == .baseline(id),"B4 immediate check before auto-return")
        runLoop(0.6)
        check(m.page == .item(id),"B4 auto-return")
        click("details:members")
        check(m.page == .members(id),"B2 members")
        m.search = "new.example"; key(36,m)
        check(m.page == .members(id) && m.search.isEmpty && m.watches[0].members?.last == .host("new.example"),"B2 inline join")
        key(53,m)
        check(m.page == .item(id),"B2 back via members")
        m.showAdd()
        check(!m.candidateOrder.contains(Monitor.gptID),"B2 complete preset not suggested twice")
        for (page,parent) in [(WatchPage.baseline(id),WatchPage.item(id)),(.members(id),.item(id)),(.item(id),.apps),(.add,.apps)] {
            m.navigate(page); m.escape(); check(m.page == parent,"B2 enter/back \(page)")
        }
        m.navigate(.baseline(id)); m.select(.item(watch.id),acknowledge:true)
        check(m.page == .apps,"B2 toggle selected watch returns apps")
        m.select(.item(watch.id),acknowledge:true); check(m.page == .item(id),"B2 select watch")
        m.select(.nodes([Demo.japan])); check(m.page == .apps && m.focus == .nodes([Demo.japan]),"B2 node returns apps and focuses chart")
        m.navigate(.baseline(id)); m.setBaseline(.node(Demo.japan),for:id)
        for i in 0..<20 { m.navigate(i%2 == 0 ? .baseline(id) : .members(id)) }
        m.navigate(.item(id)); m.navigate(.members(id)); runLoop(0.6)
        check(m.page == .members(id),"B9 delayed baseline return cannot override last of20")
        check(m.pageDirection == 1 && Motion.offset(direction:1,reduced:true) == 0 && Motion.offset(direction:-1,reduced:false) == -56,"B9 reduced motion fades without translation")
        m.escape()
        check(m.pageDirection == -1 && Motion.offset(direction:m.pageDirection,reduced:true) == 0,"B9 reduced back")
        m.navigate(.apps)
        let addKey = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command],timestamp:uptime(),windowNumber:window.windowNumber,context:nil,characters:"n",charactersIgnoringModifiers:"n",isARepeat:false,keyCode:45)!
        check(m.handle(addKey) && m.page == .add,"B7 command N")
        m.search = "keyboard.example"; key(36,m)
        let keyboardID = Subject.host("keyboard.example")
        check(m.page == .item(keyboardID),"B7 keyboard add")
        m.traffic.rows.append(Demo.row(3,host:"keyboard.example",app:1,node:direct,speed:2,mb:1,minutes:1))
        key(36,m); runLoop(0.4)
        check(m.page == .item(keyboardID) && m.watches[0].expected == .node(direct),"B7 keyboard-compatible baseline")
        click("details:members")
        check(m.page == .members(keyboardID),"B2 single joins directly")
        key(53,m); runLoop(0.5)
        check(m.page == .item(keyboardID) && frames["details:name"] == nil,"B2 single returns to immutable detail")
        let first = m.watches[0], second = m.watches[1]
        for i in 0..<20 {
            let row = (i/2).isMultiple(of:2) ? second : first
            click("watch:"+row.linkToken,settle:0.015)
            check(m.page == (i.isMultiple(of:2) ? .item(row.id) : .apps),"B9 click \(i)")
        }
        runLoop(0.5)
        check(m.page == .apps && frames["pane:header"] == nil && frames["search:header"] == nil && frames["details:members"] == nil,"B9 one final view")
        print("PASS B1 native3click restart; B2 all5pages/back; B7 search Enter; B9 rapid20 last wins/reduced56->0")
    }
    static func migration32() throws {
        let folder = URL(fileURLWithPath:".build/migration32-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:folder) }
        let file = WatchFile(url:folder.appendingPathComponent("watches.plist"))
        let old = Watch(id:.host("exact.example"),last:[Demo.jp],change:Demo.sg,nodes:[Demo.japan],expected:.node(Demo.japan),reference:[Demo.jp],reminders:false,mutedUntil:Date().addingTimeInterval(500),route:SavedRoute(status:.wrong,actual:[ActualExit(node:Demo31.us)],wrong:[ActualExit(node:Demo31.us)]))
        let peer = Watch(id:.app("Peer"))
        try file.save([peer,old,Watch(id:.host("tail.example"))])
        let m = Monitor(file:file,source:{nil}); m.traffic.online = true
        var use = NodeUsage(); use.record(nodes:[Demo.japan],at:Date(),calendar:.current)
        m.routing.records.usage[old.linkToken] = use
        let record = WrongRecord(start:Date(),expected:.node(Demo.japan),actual:[ActualExit(node:Demo31.us)],notifiedAt:Date(),notificationKey:"keep",activeNotified:true,lastActivity:Date())
        m.routing.records.recent[old.linkToken] = record; m.save()
        let oldBytes = try PropertyListEncoder().encode(m.watches)
        let read = Monitor(file:file,source:{nil})
        check(try PropertyListEncoder().encode(read.watches) == oldBytes,"B13 3.1 watches unchanged")
        check(read.routing.records.recent[old.linkToken]?.notificationKey == "keep","B13 records unchanged")
        var point = Point(time:1,segment:0,total:Pair(down:40))
        point.values[.item(old.id)] = Pair(down:40)
        point.shares[old.id] = [Demo.japan:Share(down:40,count:1)]
        point.wrong.insert(old.id)
        m.traffic.history.points = [point]
        m.activeWatches.insert(old.id)
        m.navigate(.members(old.id)); m.addMember(.host("second.example"),to:old.id)
        let group = m.watches[1], archive = m.routing.archive(group)
        check(group.isGroup && group.title == old.title && group.expected == old.expected && group.reference == old.reference && group.last == old.last && group.change == old.change && group.nodes == old.nodes && group.reminders == old.reminders && group.mutedUntil == old.mutedUntil && group.route == old.route,"B5 conversion retains every Watch field")
        check(m.traffic.current?.value(.item(group.id)).down == 40 && m.traffic.current?.shares[group.id]?[Demo.japan]?.count == 1 && m.traffic.current?.wrong == [group.id] && m.activeWatches == [group.id],"B5 chart history and active selection migrate")
        check(group.members == [old.id,.host("second.example")] && m.watches[0].id == peer.id && m.page == .members(group.id) && m.focus == .item(group.id),"B5 sort/focus/members migrate")
        check(archive.recent?.notificationKey == "keep" && archive.usage != nil && m.routing.records.recent[old.linkToken] == nil,"B5 statistics/recent rekeyed")
        check(Destination.watch(old.linkToken).focus(in:m.watches) == .item(group.id),"B5 old notification link opens group")
        m.mute(old.linkToken); check((m.watches[1].mutedUntil ?? .distantPast) > Date(),"B5 old notification mute resolves")
        m.rename(group.id,to:"Renamed"); m.rename(group.id,to:"")
        check(m.watches[1].title == "Renamed","B5 rename and empty restores")
        m.removeMember(.host("second.example"),from:group.id); m.removeMember(old.id,from:group.id)
        check(m.watches[1].members == [old.id],"B5 last member cannot be removed")
        let before = m.watches[1], beforeRecent = m.routing.records.recent[before.linkToken]!
        m.remove(before.id); check(m.removal?.index == 1 && m.page == .apps && m.routing.records.recent[before.linkToken] == nil,"B5 unwatch removes records and keeps undo position")
        m.undoRemoval()
        let restored = m.watches[1]
        check(m.activeWatches == [restored.id],"B5 active watches restored")
        check(try PropertyListEncoder().encode(restored) == PropertyListEncoder().encode(before),"B5 undo exact Watch restoration")
        check(m.routing.records.recent[restored.linkToken]?.start == beforeRecent.start && m.routing.records.usage[restored.linkToken] != nil && m.focus == .item(restored.id),"B5 undo route records/sort/focus")
        let reopened = Monitor(file:file,source:{nil})
        check(Destination.watch(old.linkToken).focus(in:reopened.watches) == .item(restored.id),"B5 aliases persist restart")
        reopened.add(old.id)
        check(reopened.watches[0].linkToken != old.linkToken && Destination.watch(old.linkToken).focus(in:reopened.watches) == .item(restored.id),"B5 original URL after re-adding single")
        reopened.mute(old.linkToken)
        check(reopened.watches[0].mutedUntil == nil && reopened.watches[2].mutedUntil != nil,"B5 mute does not leak to re-added single")
        m.remove(restored.id); runLoop(5.1); check(m.removal == nil,"B5 undo expires after5s")
        // A pending confirmation must retain its original deadline through conversion.
        let n = Monitor(source:{nil}); n.traffic.online = true
        let w = Watch(id:.host("pending.example"),expected:.node(Demo.japan))
        n.watches = [w]
        let flow = Connection(id:"pending",metadata:.init(host:w.id.name),download:1,upload:0,chains:[Demo31.us])
        let origin = Date()
        for time in [0.0,2.0] { n.routing.update(watches:[w],flows:[flow],online:true,nodes:nil,measurements:[],time:time,date:origin.addingTimeInterval(time),calendar:.current) }
        let deadline = n.routing.nextNoticeTime
        n.addMember(.host("new.example"),to:w.id)
        check(n.routing.nextNoticeTime == deadline && deadline != nil,"B5 conversion retains confirmed notice deadline")
        let newID = n.watches[0].id
        n.remove(newID)
        check(n.routing.nextNoticeTime == nil,"B5 removed queued notice")
        n.undoRemoval()
        check(n.routing.nextNoticeTime == deadline,"B5 queued notice deadline restored by undo")
        let notices = n.routing.takeNotices(at:20,date:origin.addingTimeInterval(20),watches:n.watches)
        check(notices.count == 1 && notices[0].id == n.watches[0].id,"B5 queued notice rekeys once")
        print("PASS B5 all Watch fields, aliases restart, mute, per-item records, sort, focus, last-member, undo5s, queued notification deadline; B13 old records")
    }
    static func baseline32() throws {
        for (state,expected) in [("ip",Expectation.ip(Demo.jp.ip)),("node",.node(Demo.japan)),("direct",.node(direct))] {
            let m = Monitor(source:{nil}); m.traffic.online = true
            let w = Watch(id:.host("sample.example")); m.watches = [w]
            let node = state == "direct" ? direct : Demo.japan
            m.traffic.rows = [Line(connection:Connection(id:"one",metadata:.init(host:w.id.name),download:1,upload:0,chains:[node]),speed:Pair(down:1),age:1)]
            m.evidence.hosts[w.id.name] = Finding(route:Route(node:node,rule:"Match"),location:state == "ip" ? Demo.jp : nil)
            m.useCurrent(w.id); check(m.watches[0].expected == expected,"B3 use current "+state)
        }
        let single = Demo32.model("single")
        check(single.currentExits(single.pageWatch!).first?.suggestedBaseline == .node(direct),"B3 direct preview ignores an attached IP")
        let multi = Demo32.model("multiple"); multi.watches[0].expected = nil
        multi.useCurrent(Demo31.id); check(multi.page == .baseline(Demo31.id) && multi.watches[0].expected == nil,"B3 multiple requires choice")
        let unknown = Monitor(source:{nil}); unknown.watches = [Watch(id:.host("unknown.example"))]
        unknown.navigate(.item(unknown.watches[0].id)); unknown.useCurrent(unknown.watches[0].id)
        check(unknown.watches[0].expected == nil && unknown.page == .item(unknown.watches[0].id),"B3 completely unknown disabled")
        let m = Demo32.model("base"), id = Demo31.id
        for value in [Expectation.node(Demo.japan),.node(direct),.node(Demo31.us),.ip("2001:0db8:1234:5678:90ab:cdef:1234:5678")] {
            m.setBaseline(value,for:id,returnAfter:false)
            check(m.watches[0].expected == (value == .ip("2001:0db8:1234:5678:90ab:cdef:1234:5678") ? .ip("2001:db8:1234:5678:90ab:cdef:1234:5678") : value),"B4 option saves")
        }
        let previous = m.watches[0].expected; m.setBaseline(.ip("999.1.2.3"),for:id)
        check(m.watches[0].expected == previous && m.inputError == "invalid","B4 invalid stays without saving")
        m.setBaseline(nil,for:id,returnAfter:false); check(m.watches[0].expected == nil,"B4 none")
        let rec = Demo32.model("recommended"), configured = rec.watches[0]
        check(rec.recommendedNode(configured,exits:rec.currentExits(configured))?.share == 0.92 && configured.expected == .ip(Demo.jp.ip),"B4 optional recommendation")
        check(rec.recommendedNode(configured,exits:[ActualExit(node:Demo31.us)]) == nil,"B4 no duplicate recommendation")
        rec.setBaseline(.node(Demo31.us),for:id,returnAfter:false)
        check(rec.watches[0].expected == .node(Demo31.us),"B4 recommendation can be selected")
        let unreported = Demo32.model("completely-unknown")
        unreported.traffic.rows = [Line(connection:Connection(id:"none",metadata:.init(host:"no-traffic.example"),download:0,upload:0),speed:Pair(),age:0)]
        unreported.useCurrent(unreported.watches[0].id)
        check(unreported.watches[0].expected == nil,"B3 missing chains cannot be a node")
        let denied = Demo32.model("denied"), off = Demo32.model("login-off")
        check(denied.system.permission == .denied && !off.system.loginEnabled && off.system.permission == .authorized,"B6 permission and login independent")
        for (fixture,status) in [("idle",RouteStatus.idle),("unknown",.unverified),("missing",.missing),("muted",.wrong)] {
            let model = Demo32.model(fixture)
            check(model.routing.results[id]?.status == status,"B6 "+fixture)
            if fixture == "idle" { check(!model.currentExits(model.watches[0]).isEmpty,"B6 dim last known exit") }
            if fixture == "muted" { check((model.watches[0].mutedUntil ?? .distantPast) > Date(),"B6 mute retained") }
        }
        let mute = Demo32.model("muted"); mute.toggleMute(id); check(mute.watches[0].mutedUntil == nil,"B6 unmute")
        print("PASS B3 IP/direct/node/multiple/unknown; B4 all options IPv6 invalid none; B6 mute/unmute")
    }
    static func refresh32() throws {
        let m = Demo32.model("add")
        m.traffic.rows = Demo.rows(80)
        m.freezeCandidates()
        let size = CGSize(width:1140,height:740)
        let window = DashboardWindow(model:m); window.isReleasedWhenClosed = false; window.makeKeyAndOrderFront(nil)
        let host = window.contentView!.subviews.first as! DashboardHost
        host.layoutSubtreeIfNeeded(); runLoop(0.5)
        defer { window.close() }
        guard let editor = window.firstResponder as? NSTextView else { check(false,"B8 search first responder"); return }
        func findList(_ view:NSView) -> NSScrollView? {
            if let list = view as? NSScrollView, (list.documentView?.bounds.height ?? 0) > 600 { return list }
            return view.subviews.compactMap(findList).first
        }
        guard let list = findList(host) else { check(false,"B8 scrollable native results"); return }
        list.contentView.scroll(to:NSPoint(x:0,y:180)); list.reflectScrolledClipView(list.contentView)
        runLoop(0.1)
        let y = list.contentView.bounds.minY, order = m.candidateOrder
        m.accept(Sample(downloadTotal:100,uploadTotal:0,connections:Demo.rows(80).map(\.connection).reversed()),time:300)
        runLoop(0.12)
        check(y > 0 && abs(list.contentView.bounds.minY-y)<0.5 && order == m.candidateOrder && window.firstResponder === editor,"B8 nonempty scroll + row order + focus retained")
        m.navigate(.item(m.watches[0].id)); runLoop(0.5); m.showAdd(); runLoop(0.5)
        guard let restoredList = findList(host),let editor = window.firstResponder as? NSTextView else { check(false,"C5 restored editor"); return }
        check(abs(restoredList.contentView.bounds.minY-y)<0.5,"C5 return restores exact scroll offset")
        editor.insertText("typed.example",replacementRange:NSRange(location:NSNotFound,length:0))
        let before = m.candidates.map(\.id), responder = window.firstResponder
        for i in 0..<4 {
            m.accept(Sample(downloadTotal:Double(1000+i),uploadTotal:0,connections:Demo.rows(80).map(\.connection).reversed()),time:Double(302+i*2))
            host.layoutSubtreeIfNeeded(); runLoop(0.03)
            check(m.search == "typed.example" && window.firstResponder === responder && editor.string == "typed.example","B8 refresh preserves search/focus")
        }
        check(m.candidates.prefix(before.count).map(\.id) == before,"B8 frozen row order")
        m.navigate(.item(m.watches[0].id)); runLoop(0.5); m.showAdd(); runLoop(0.5)
        check((window.firstResponder as? NSTextView)?.string == "typed.example","C5 return restores search and focus")
        m.navigate(.item(m.watches[0].id)); runLoop(0.5)
        // The group-name and IP fields use stable @State and identities. Exercise
        // them as native text editors, then refresh while editing and scrolling.
        let group = Demo32.model("set")
        host.rootView = Dashboard(model:group); runLoop(0.4)
        func clickAt(_ x:Double,_ y:Double) {
            let down = NSEvent.mouseEvent(with:.leftMouseDown,location:NSPoint(x:x,y:size.height-y),modifierFlags:[],timestamp:uptime(),windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            let up = NSEvent.mouseEvent(with:.leftMouseUp,location:down.locationInWindow,modifierFlags:[],timestamp:uptime(),windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            NSApp.postEvent(up,atStart:true); host.mouseDown(with:down)
            while let pending = NSApp.nextEvent(matching:.leftMouseUp,until:Date(),inMode:.default,dequeue:true) { host.mouseUp(with:pending) }
            runLoop(0.12)
        }
        clickAt(660,520); runLoop(0.1)
        if let name = window.firstResponder as? NSTextView {
            name.selectAll(nil); name.insertText("仍在输入的组名",replacementRange:NSRange(location:NSNotFound,length:0))
            let first = window.firstResponder
            for i in 0..<3 { group.accept(nil,time:Double(304+i*2)); host.layoutSubtreeIfNeeded(); runLoop(0.03) }
            check(name.string == "仍在输入的组名" && window.firstResponder === first && group.page == .item(Demo31.id),"B8 name survives offline refresh")
        } else { check(false,"B8 name native editor") }
        group.navigate(.baseline(Demo31.id)); runLoop(0.5)
        check(group.watches[0].title == "仍在输入的组名","B5 focus loss commits name")
        guard let input = window.firstResponder as? NSTextView else { check(false,"B8 IP editor"); return }
        input.selectAll(nil); input.insertText("2001:db8::abcd",replacementRange:NSRange(location:NSNotFound,length:0))
        let first = window.firstResponder
        for i in 0..<3 { group.accept(nil,time:Double(312+i*2)); host.layoutSubtreeIfNeeded(); runLoop(0.03) }
        check(input.string == "2001:db8::abcd" && window.firstResponder === first,"B8 IP survives refresh")
        input.selectAll(nil); input.insertText("999.1.2.3",replacementRange:NSRange(location:NSNotFound,length:0))
        let old = group.watches[0].expected
        input.doCommand(by:#selector(NSResponder.insertNewline(_:))); runLoop(0.3)
        input.setSelectedRange(NSRange(location:input.string.utf16.count,length:0))
        check(group.baselineOptions?.isEmpty == true && group.page == .baseline(Demo31.id) && group.watches[0].expected == old,"B4 native invalid IP")
        host.layoutSubtreeIfNeeded()
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2280,pixelsHigh:1480,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        bitmap.size = size; host.cacheDisplay(in:host.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/acceptance/3.3-regression-invalid.png"))
        print("PASS B8 page return restores scroll/search/focus; native search/name/IP editors and focus survive2s refresh, frozen order, offline page retained")
    }
    static func layoutFrames32(_ model: Monitor,width:Double = 1140,height:Double = 740,scroll:Bool = false) -> [String:CGRect] {
        var f = [String:CGRect]()
        let root = ScrollViewReader { proxy in
            Dashboard(model:model).coordinateSpace(name:"columns").onPreferenceChange(ColumnBounds.self) { f = $0 }
                .onAppear { if scroll, let w = model.pageWatch { DispatchQueue.main.asyncAfter(deadline:.now()+0.05) { proxy.scrollTo("members-bottom-"+w.linkToken,anchor:.bottom) } } }
        }.frame(width:width,height:height)
        let window = NSWindow(contentRect:CGRect(x:0,y:0,width:width,height:height),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false; window.contentView = NSHostingView(rootView:root)
        window.contentView!.layoutSubtreeIfNeeded(); runLoop(0.2); window.close()
        return f
    }
    // Measure rendered controls and glyphs, not their layout containers.
    static func visualFrames<V:View>(_ view:V,size:CGSize) -> [String:CGRect] {
        var bounds = [String:CGRect]()
        let root = view.frame(width:size.width,height:size.height)
            .coordinateSpace(name:"columns").onPreferenceChange(ColumnBounds.self) { bounds = $0 }
        let window = NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView:root)
        window.contentView!.layoutSubtreeIfNeeded()
        runLoop(0.12)
        window.close()
        return bounds
    }
    static func peerPixels(_ model:Monitor,width:Double,height:Double) -> NSBitmapImageRep {
        let size = CGSize(width:width,height:height)
        let window = NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView:Dashboard(model:model).frame(width:width,height:height))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        runLoop(0.12)
        let secondRow = CGRect(x:24,y:Layout(width:width,height:height).split+44+36,width:width/2-48,height:36)
        let bitmap = host.bitmapImageRepForCachingDisplay(in:secondRow)!
        host.cacheDisplay(in:secondRow,to:bitmap)
        return bitmap
    }
    static func visualReview32(width:Double,height:Double,evidence:inout [String]) {
        let menu = Demo32.model("set")
        let panel = PulsePanel(model:menu,system:menu.system,open:{},quit:{})
        let menuToggle = visualFrames(panel,size:CGSize(width:320,height:360))["panel:toggle"]!
        check(abs(menuToggle.maxX-302)<0.5 && menuToggle.width == 30,"B11 menu retains right inset18")
        let peer = Demo32.model("set")
        let selected = peerPixels(peer,width:width,height:height)
        peer.navigate(.apps)
        let plain = peerPixels(peer,width:width,height:height)
        peer.traffic.online = false
        let offline = peerPixels(peer,width:width,height:height)
        func peak(_ bitmap:NSBitmapImageRep) -> Int {
            var maxRed = 0
            var pixel = [Int](repeating:0,count:bitmap.samplesPerPixel)
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    bitmap.getPixel(&pixel,atX:x,y:y)
                    maxRed = max(maxRed,pixel[0])
                }
            }
            return maxRed
        }
        let peaks = [plain,selected,offline].map(peak)
        check(peaks[0]>200 && peaks[1] == peaks[0] && peaks[2] < peaks[0]/2,"B11 unselected watch stays bright only online")
        check(selected.representation(using:.png,properties:[:]) == plain.representation(using:.png,properties:[:]),"B11 peer row pixels unchanged")
        evidence.append("\(Int(width)) peer red peaks normal/selected/offline=\(peaks); same peer pixels, menu capsule=\(menuToggle)")
        let long = Demo32.model("long")
        let token = long.watches[0].linkToken
        let f = layoutFrames32(long,width:width,height:height)
        let name = f[token+":name"]!, flag = f[token+":icon:0"]!
        check(abs(flag.minX-name.maxX-10)<0.5 && abs(name.minX-64)<0.5,"B11 no empty hint before actual flag")
        let wide = String(repeating:"很长的节点",count:10)
        long.watches[0].expected = .node(wide)
        let hinted = layoutFrames32(long,width:width,height:height)
        let hintName = hinted[token+":name"]!
        check(hintName.width >= 60 && hintName.width == name.width,"B11 removed hint leaves all space for title")
        for map in [f,hinted] {
            for w in long.watches {
                check(abs(map[w.linkToken+":flag"]!.maxX-flag.maxX)<0.5 && abs(map[w.linkToken+":ip"]!.maxX-f[token+":ip"]!.maxX)<0.5,"B11 name never displaces flag or IP")
            }
        }
        evidence.append("\(Int(width)) name no hint=\(name.width), gap=\(flag.minX-name.maxX), with long hint=\(hintName.width); flag/IP right=\(flag.maxX)/\(f[token+":ip"]!.maxX)")
        let browser = Demo32.model("browser")
        let safari = Watch(id:.app("Safari"))
        browser.watches.append(safari)
        let mixed = layoutFrames32(browser,width:width,height:height)
        func gap(_ frames:[String:CGRect],_ key:String,_ index:Int = 0) -> CGFloat {
            frames[key+":icon:\(index+1)"]!.minX-frames[key+":icon:\(index)"]!.maxX
        }
        let member = "member:Safari"
        let houseGaps = [gap(mixed,member),gap(mixed,safari.linkToken)]
        check(houseGaps.allSatisfy { abs($0-4)<0.5 },"B11 direct and flag separated on both lists")
        browser.traffic.rows.removeAll { $0.connection.node == direct }
        browser.traffic.rows.append(Demo.row(91,host:"extra.example",app:0,node:Demo.singapore,speed:1,mb:1,minutes:1))
        browser.evidence.hosts["extra.example"] = Finding(route:Route(node:Demo.singapore,rule:"Match"),location:Demo.sg)
        let flags = layoutFrames32(browser,width:width,height:height)
        let flagGaps = [gap(flags,member),gap(flags,safari.linkToken)]
        check(abs(flagGaps[0]+3)<0.5 && abs(flagGaps[1]+5)<0.5,"B11 flag-only overlap preserved")
        for codes in [["JP",direct],["JP",direct,"SG"],[direct,"JP","SG"]] {
            let strip = ExitIcons(codes:codes,overlap:5,columnKey:"mixed")
            let rects = visualFrames(strip,size:CGSize(width:100,height:30))
            for i in 1..<codes.count {
                let expected:CGFloat = codes[i-1] == direct || codes[i] == direct ? 4 : -5
                check(abs(gap(rects,"mixed",i-1)-expected)<0.5,"B11 mixed icon neighbors")
            }
        }
        evidence.append("\(Int(width)) member/watch direct gaps=\(houseGaps), flags-only gaps=\(flagGaps)")
    }
    static func layout32() throws {
        var evidence = [String]()
        for width in [1140.0,720.0] {
            visualReview32(width:width,height:width == 720 ? 640 : 740,evidence:&evidence)
            let m = Demo32.model("multiple")
            let f = layoutFrames32(m,width:width,height:width == 720 ? 640 : 740)
            for field in ["flag","node","ip"] {
                let columns = (0..<3).compactMap { f["details:actual-\($0):"+field] }
                check(columns.count == 3 && columns.allSatisfy { abs($0.minX-columns[0].minX)<0.5 && abs($0.maxX-columns[0].maxX)<0.5 },"B11 actual "+field+" columns")
            }
            let labels = ["现在","基准","提醒","包含"].compactMap { f["label:"+$0] }
            check(labels.count == 4 && labels.allSatisfy { abs($0.width-(width == 720 ? 48 : 63))<0.5 && abs($0.minX-labels[0].minX)<0.5 },"B11 label48/63 aligned")
            let ips = m.watches.compactMap { f[$0.linkToken+":ip"] }
            check(ips.count == 3 && ips.allSatisfy { abs($0.maxX-ips[0].maxX)<0.5 },"B11 left IP aligned")
            let topRow = f["watch:"+m.watches[0].linkToken]!
            check(abs(topRow.midY-labels[0].midY)<0.5 && abs(topRow.height-36)<0.5,"B11 row centers and height")
            let header = f["pane:header"]!, add = f["action:add"]!
            check(abs(header.minY-add.minY+4)<0.5,"B11 prototype heading top508 vs512")
            for state in ["add","item","set","bad","base","mem"] {
                let pageModel = Demo32.model(state)
                let bounds = layoutFrames32(pageModel,width:width,height:width == 720 ? 640 : 740)
                if state == "set" || state == "bad" {
                    let capsule = bounds["details:toggle"]!
                    let right = [bounds["details:actual-0:ip"]!.maxX,bounds["details:chevron"]!.maxX,capsule.maxX]
                    check(capsule.size == CGSize(width:30,height:18) && right.allSatisfy { abs($0-width+32)<=0.5 } && right.max()!-right.min()! <= 0.5,"B11 capsule, IP, chevron right")
                    evidence.append("\(Int(width)) \(state) IP/chevron/capsule right=\(right)")
                    if state == "bad" { check(bounds["details:mute"] == nil,"B11 mute is in menu") }
                }
                let first = bounds["watch:"+pageModel.watches[0].linkToken]!
                let key = ["add":"candidate:0","base":"option:"+Demo.jp.ip,"mem":"memberRow:Terminal"][state] ?? "label:现在"
                let right = bounds[key]!
                check(abs(first.midY-right.midY)<0.5 && abs(first.height-36)<0.5 && right.minX > width/2 && right.maxX <= width,"B11 first row "+state)
                evidence.append("\(Int(width)) \(state) left=\(first) right=\(right)")
            }
            evidence.append("\(Int(width)): labels width48/63, flag/name/IP errors<0.5, pane header \(header), left add \(add)")
            m.page = .members(Demo31.id)
            m.watches[0].members = (0..<12).map { .host("member-\($0).example") }
            let top = layoutFrames32(m,width:width,height:640)
            check(top["members:fade"] != nil,"B11 overflow fade visible")
            let bottom = layoutFrames32(m,width:width,height:640,scroll:true)
            let last = bottom["memberRow:member-11.example"]!, viewport = bottom["members:viewport"]!
            check(last.maxY <= viewport.maxY-15.5 && last.minY >= viewport.minY && bottom["members:fade"] == nil,"B11 last row scrolls with16pt margin")
            evidence.append("members bottom \(last.maxY), viewport \(viewport.maxY), bottom>=16, fade disappears")
        }
        try evidence.joined(separator:"\n").write(toFile:".build/acceptance/3.3-regression-列对齐.txt",atomically:true,encoding:.utf8)
        print("PASS B11 1140/720 label48/63 rows36 flag/name/IP<0.5, scroll bottom16 fade")
    }
    // Sample the last illuminated pixel in each row in the actual 2x PNG.
    // Glyph side bearings and capsule bounds can differ by a device pixel.
    static func verifyRightEdge(_ filename:String,sheet:Bool) throws {
        let url = URL(fileURLWithPath:".build/acceptance/"+filename+".png")
        let bitmap = NSBitmapImageRep(data:try Data(contentsOf:url))!
        let edge = (sheet ? 1158 : 688)*2, reminder = (sheet ? 684 : 550)*2
        var pixel = [Int](repeating:0,count:bitmap.samplesPerPixel)
        let positions: [Double] = [reminder-144,reminder-72,reminder].map { center in
            for x in stride(from:edge+20,through:edge-80,by:-1) {
                for y in (center-22)..<(center+22) {
                    bitmap.getPixel(&pixel,atX:x,y:y)
                    if max(pixel[0],pixel[1],pixel[2]) > 64 { return Double(x)/2 }
                }
            }
            return -1
        }
        print("B11 PNG",filename,"IP/chevron/capsule",positions)
        check(positions.min()! > 0 && positions.max()!-positions.min()! <= 0.5,"B11 actual pixels within 0.5pt "+filename)
    }
    static func captures32() throws {
        var index = ["# 3.3 回归截图索引","","全部为虚构连接、节点及文档专用 IP。使用产品原生 SwiftUI 视图渲染，2 倍图。","","| 文件 | 像素 | 内容 |","| --- | --- | --- |"]
        let names = ["add":"添加","item":"未设基准","set":"已设基准","bad":"走错","base":"选择基准","mem":"包含","multiple":"三个出口","unknown":"不确定","missing":"基准节点已不存在","denied":"系统通知未开启","login-off":"开机启动已关","muted":"今天已静音","undo":"撤销提示","long":"长名称和 IPv6","idle":"没有流量","nodes":"其他节点","join":"加入成员","single":"单项详情","browser":"浏览器提示","recent":"最近走错","recommended":"常用节点 92%","completely-unknown":"完全未知，按钮禁用"]
        func capture(_ state:String,_ filename:String,width:Double = 1140,height:Double = 740,sheet:Bool = false) throws {
            let m = Demo32.model(state)
            let window = ZStack(alignment:.topLeading) {
                Dashboard(model:m)
                HStack(spacing:8) { ForEach([0xFF5F57,0xFEBC2E,0x28C840],id:\.self) { Circle().fill(Color(hex:$0)).frame(width:12,height:12) } }.padding(18)
            }.frame(width:width,height:height)
            if sheet {
                try png(VStack(spacing:14) { window.clipShape(RoundedRectangle(cornerRadius:11)); Text("原生实现，使用虚构数据").face(12) }.offset(y:3).frame(width:1240,height:880).background(Color(hex:0x26282C)),filename,size:CGSize(width:1240,height:880))
            } else { try png(window,filename,size:CGSize(width:width,height:height)) }
            if state == "set" || state == "bad" { try verifyRightEdge(filename,sheet:sheet) }
            index.append("| [\(filename)](\(filename).png) | \(Int((sheet ? 1240 : width)*2))×\(Int((sheet ? 880 : height)*2)) | \(names[state] ?? state) |")
        }
        for (state,name) in [("add","1-添加"),("item","2-未设基准"),("set","3-已设基准"),("bad","4-走错"),("base","5-选基准"),("mem","6-包含")] {
            try capture(state,"3.3-regression-"+name,sheet:true)
            try capture(state,"3.3-regression-720-"+name,width:720,height:640)
        }
        for state in ["multiple","unknown","missing","denied","login-off","muted","undo","long","idle","nodes","join","single","browser","recent","recommended","completely-unknown"] { try capture(state,"3.3-regression-"+state); try capture(state,"3.3-regression-720-"+state,width:720,height:640) }
        index.append("| [非法 IP](3.3-regression-invalid.png) | 2280×1480 | 原生回车提交后仍在输入框 |")
        try png(Card(data:.demo,placeholder:true).background(Ink.bg),"3.3-regression-组件占位",size:CGSize(width:344,height:344))
        index.append("| [组件占位](3.3-regression-组件占位.png) | 688×688 | 中性图形 |")
        index.append("| [README](3.3-regression-README.png) | 2280×1480 | 看板示例 |")
        index += ["","## 按验收项查看","","B1–B3 对应 1–3、multiple、completely-unknown 与 single。B2 另见 5、6、nodes、join。B4 对应 5、recommended、long 和 invalid。B5 对应 6、single、browser 和 undo，数据恢复见报告。B6 对应 4、unknown、missing、denied、login-off、muted、idle、recent。B7–B10 的输入、辅助功能、动效与性能见报告及原始日志。B11 对应 1–6 与 720 同名图，另见列坐标。B12、B13 见术语检查与兼容日志。B14 对应组件占位。"]
        try index.joined(separator:"\n").write(toFile:".build/acceptance/3.3-regression-截图索引.md",atomically:true,encoding:.utf8)
        let picture = ZStack(alignment:.topLeading) { Dashboard(model:Demo32.model("set")); HStack(spacing:8) { ForEach([0xFF5F57,0xFEBC2E,0x28C840],id:\.self) { Circle().fill(Color(hex:$0)).frame(width:12,height:12) } }.padding(18) }.frame(width:1140,height:740)
        try png(picture,"3.3-regression-README",size:CGSize(width:1140,height:740))
    }
    static func placeholder32() throws {
        // A placeholder must be identical for empty and richly populated
        // snapshots, and match the neutral geometry alone in all sizes.
        do {
            let size = CGSize(width:344,height:344)
            @MainActor func pixels<V:View>(_ content:V) -> Data {
                let renderer = ImageRenderer(content:content.frame(width:size.width,height:size.height).background(Ink.bg))
                renderer.scale = 2
                return renderer.cgImage!.dataProvider!.data! as Data
            }
            let shapes = pixels(WidgetPlaceholder())
            check(shapes == pixels(Card(data:.demo,placeholder:true)) && shapes == pixels(Card(data:.unavailable,placeholder:true)),"B14 no content passes through placeholder")
        }
        for folder in ["Sources","Widget","."] {
            let files = folder == "." ? ["README.md"] : try FileManager.default.contentsOfDirectory(atPath:folder).filter { $0.hasSuffix(".swift") }
            for file in files {
                let source = try String(contentsOfFile:folder+"/"+file,encoding:.utf8)
                check(!source.contains("应走") && !source.contains("实走"),"B12 terminology in "+file)
            }
        }
        print("PASS B12 product terminology B14 neutral large placeholder, demo/empty pixel equality")
    }
    static func pageFrames32() throws {
        let m = Demo32.model("set")
        let window = DashboardWindow(model:m); window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil); runLoop(0.5)
        let host = window.contentView!.subviews.first as! DashboardHost
        defer { window.close() }
        let pages: [WatchPage] = [.item(Demo31.id),.baseline(Demo31.id),.members(Demo31.id),.add,.apps]
        var work = [Double](), cadence = [Double](), callback = [Double](), last = uptime(), n = 0
        let started = uptime()
        let sampler = DisplaySample()
        let link = window.displayLink(target:sampler,selector:#selector(DisplaySample.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum:60,maximum:60,preferred:60)
        var previous: Double?
        sampler.capture = { frame in
            let start = uptime()
            if let previous {
                cadence.append((frame.timestamp-previous)*1000)
                callback.append((start-last)*1000)
            }
            previous = frame.timestamp
            last = start
            if n%21 == 0 { m.navigate(pages[(n/21+1)%pages.count]) }
            host.layoutSubtreeIfNeeded(); window.displayIfNeeded(); CATransaction.flush()
            work.append((uptime()-start)*1000); n += 1
        }
        link.add(to:.main,forMode:.common)
        while uptime()-started < 12 && n < 504 { runLoop(0.002) }
        link.invalidate()
        check(work.count > 400,"B10 measured at least400 display callbacks")
        func stats(_ values:[Double]) -> [String:Double] { let x = values.sorted(); return ["median_ms":x[x.count/2],"p95_ms":x[Int(ceil(Double(x.count)*0.95))-1],"max_ms":x.last!] }
        let result: [String:Any] = ["frames":work.count,"duration":uptime()-started,"frame_work":stats(work),"display_interval":stats(cadence),"callback_interval":stats(callback),"vsync_within_16_7":Double(cadence.filter{$0 <= 16.7}.count)/Double(cadence.count),"synthetic":true,"scope":"main-thread layout/display/CATransaction submission; compositor presentation not measured"]
        try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:".build/acceptance/3.3-frames.json"))
        print("B10 FRAME",String(data:try JSONSerialization.data(withJSONObject:result,options:.sortedKeys),encoding:.utf8)!)
        check(stats(cadence)["p95_ms"]! <= 16.7,"B10 display p95 <= 16.7ms")
        check(stats(work)["p95_ms"]! <= 16.7,"B10 p95 main-thread frame work<=16.7ms")
    }
}

@MainActor private final class DisplaySample: NSObject {
    var capture: ((CADisplayLink) -> Void)?
    @objc func tick(_ link:CADisplayLink) { capture?(link) }
}
