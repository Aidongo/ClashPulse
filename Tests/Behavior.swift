import AppKit
import SwiftUI
import QuartzCore

extension Interaction {
    static func check(_ value: Bool, _ name: String) {
        guard value else { print("FAIL",name); exit(1) }
    }
    static func key(_ code: UInt16, _ model: Monitor) {
        let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                    windowNumber:0,context:nil,characters:"",charactersIgnoringModifiers:"",
                                    isARepeat:false,keyCode:code)!
        check(model.handle(event),"key \(code)")
    }
    static func behavior() throws {
        let model = Demo.model("home")
        let history = model.traffic.history
        let peaks = history.peaks(width:668)
        check(peaks.count == 3 && peaks.first == 96,"peak positions")
        let p = history.points[peaks[0]]
        check(p.leaders.map(\.app) == ["Photos","Safari"] && p.leaders[1].speed == 870*kilobyte,"peak sample")
        for i in peaks {
            let point = history.points[i]
            check(point.leaders.allSatisfy { $0.speed == point.value(.item(.app($0.app))).down },"raw hover")
        }
        let layout = Layout(width:1140,height:740)
        check(layout.span == 1076 && layout.gap(4) == 24,"chart layout")
        let many = Demo.model("many").traffic
        for width in stride(from:720,through:1440,by:4) {
            let l = Layout(width:Double(width),height:640)
            let groups = many.headerGroups(frozen:nil,slots:l.slots)
            check(groups.flatMap(\.names) == many.order+[direct,"REJECT"],"no node dropped")
            check(groups.count <= 6 && l.gap(groups.count) >= 10,"column limits")
            let used = (164+l.gap(groups.count))*Double(groups.count-1)+l.countWidth(groups.count)
            check(l.span-used >= (l.compact ? 206 : 272) && l.countWidth(groups.count) == l.blocked,"speed room")
            check((l.width-1)/2-40 >= 319 && l.split+44+5*36 <= l.height,"add bounds")
            check(groups.count == 6 || l.span < (l.compact ? 206 : 272)+l.blocked+(l.column+l.gap(0))*Double(groups.count),"use available slots")
        }
        print("PASS header and popup 720...1440 step 4")
        groupedExits()
        check(Share(down:100).fraction(of:500) == 0.2,"no normalization")
        print("PASS peaks3 rawHover top2 chart1076 ratio")
        inspection()
        for key in [Focus.item(.app("Terminal")),.nodes([Demo.japan]),.item(.host(Demo.first))] {
            model.select(key)
            check(model.focus == key && p.value(model.focus).down > 0,"focus history")
            model.select(key)
            check(model.focus == nil,"toggle off")
            model.select(key)
            self.key(53,model)
            check(model.focus == nil,"escape focus")
        }
        check(model.watches[0].change == Demo.sg,"unseen")
        model.select(.item(.host(Demo.first)),acknowledge:true)
        check(model.watches[0].change == nil,"acknowledged")
        model.toggleDetails()
        let line = model.traffic.rows[1]
        model.expand(line)
        check(model.expanded?.id == line.id && model.sources.expanded?.1 == line.connection.host,"expand")
        key(53,model)
        check(!model.details && model.expanded == nil,"escape details")
        let rows = Demo.rows(500)
        for col in Column.allCases {
            let sorted = col.ordered(rows,query:"",ascending:true)
            check(sorted.count == 500,"sort count")
            let desc = col.ordered(rows,query:"",ascending:false)
            check(sorted.first?.id != desc.first?.id,"sort \(col.rawValue)")
        }
        for q in ["Safari","Match","东京","组","video.example"] {
            let found = Column.target.ordered(rows,query:q,ascending:true)
            check(!found.isEmpty && found.allSatisfy { $0.connection.matches(q) },"search")
        }
        var traffic = Traffic()
        let sample = Sample(downloadTotal:100,uploadTotal:10,connections:rows.map(\.connection))
        traffic.sample(sample,time:0)
        traffic.sample(Sample(downloadTotal:101,uploadTotal:10),time:2)
        check(traffic.closed.count == 200 && traffic.rows.isEmpty,"closed limit")
        check(Demo.model("many").traffic.groups.map(\.names.count) == [1,1,1,3,1,1],"grouping")
        print("PASS focus3 toggle escape detailsSort6 search5 expand recent200 other3")

        let add = Demo.model("home")
        add.showAdd()
        add.search = "bad/.example"
        key(36,add)
        check(add.page.isSearch && add.watches.count == 3,"invalid")
        add.search = "NEW.example"
        key(36,add)
        check(!add.page.isSearch && add.contains(.host("new.example")) && add.sources.dormant.contains("new.example"),"add")
        add.showAdd()
        add.search = "new.example"
        key(36,add)
        check(add.page.isSearch && add.watches.count == 4,"duplicate")
        key(53,add)
        add.remove(.host("new.example"))
        check(!add.contains(.host("new.example")) && !add.page.isSearch,"remove")
        add.showAdd()
        check(add.search == "new.example","reopening add restores unfinished search")
        add.search = ""
        key(125,add); key(125,add); key(126,add)
        let candidate = add.candidates[1]
        key(36,add)
        check(add.contains(candidate.id) && !add.page.isSearch,"keyboard")
        let app = Subject.app("Terminal")
        let scoped = Demo.model("home")
        scoped.remove(app)
        scoped.add(app)
        check(scoped.exits(app).count == 2 && scoped.exits(app).allSatisfy { $0.1.location != nil },"app current nodes")
        scoped.recheck(app)
        check(scoped.sources.applications[Demo.singapore]?.contains(Demo.second) == true &&
              scoped.sources.applications[Demo.japan] == ["registry.example"],"app probe scope")
        print("PASS keyboardAdd invalid duplicate cancel appProbeScope")
        try follow()
        identity()
        presentation()

        let delays = Demo.model("untested")
        check(delays.delays.isEmpty && delays.testing.isEmpty,"no auto test")
        delays.testDelays { name in
            Thread.sleep(forTimeInterval:0.04)
            return name == Demo.japan ? 48 : 0
        }
        delays.testDelays { _ in fatalError("duplicate test") }
        check(delays.testing.count == 2 && delays.delayText(Demo.japan) == "…","testing")
        runLoop(0.15)
        check(delays.testing.isEmpty && delays.delayText(Demo.japan) == "48 ms" && delays.delayText(Demo.singapore) == "超时","latency")
        print("PASS manualDelayBatch testing success timeout noDuplicate")

        try sampleCycle()
    }

    static func groupedExits() {
        let model = Demo.model("narrow-focus")
        let rows = model.traffic.rows.filter { model.focus!.matches($0.connection) }
        func display() -> FocusExit { model.focusExit(rows,grouped:true) }
        check(display().label == "2 个出口" && display().region.isEmpty,"distinct measured exits")
        model.evidence.hosts[Demo.second]?.location = Demo.jp
        check(display().label == Demo.jp.ip && display().region == "JP","one shared exit")
        model.evidence.hosts[Demo.second] = nil
        check(display().label == Demo.jp.ip && display().help.contains(Demo.jp.ip),"partial measurements")
        model.evidence = Evidence()
        check(display().label == "不确定","no measurements")
        print("PASS groupedExits distinct, shared IP and flag, partial, none")
    }

    static func sampleCycle() throws {
        var calls = 0
        let sampler = Monitor(source:{
            calls += 1
            if calls == 2 { return nil }
            return Sample(downloadTotal:Double(calls)*1024,uploadTotal:0)
        })
        check(calls == 0 && sampler.traffic.history.points.isEmpty,"idle")
        sampler.start()
        runLoop(0.3)
        check(sampler.traffic.online,"initial")
        func wait(_ predicate: () -> Bool) {
            let deadline = uptime()+3.5
            while !predicate() && uptime() < deadline { runLoop(0.02) }
        }
        wait { calls == 2 && !sampler.traffic.online }
        check(!sampler.traffic.online,"offline")
        wait { calls == 3 && sampler.traffic.online }
        check(sampler.traffic.online && sampler.traffic.current == nil,"reconnect")
        wait { calls == 4 && sampler.traffic.current != nil }
        check(sampler.traffic.current != nil && calls == 4,"sampling")
        sampler.stop()
        runLoop(2.2)
        check(calls == 4 && sampler.traffic.closed.isEmpty && sampler.traffic.history.points.isEmpty,"stopped")
        print("PASS timer2s disconnect reconnect noSpike stop")
    }

    static func scrolling() {
        let model = Demo.model("scroll")
        let size = NSSize(width:1140,height:740)
        let window = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView:Dashboard(model:model))
        window.contentView = host
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded()
        runLoop(0.1)
        func scrollView(_ v: NSView) -> NSScrollView? {
            if let scroll = v as? NSScrollView { return scroll }
            for item in v.subviews { if let scroll = scrollView(item) { return scroll } }
            return nil
        }
        guard let scroll = scrollView(host), let doc = scroll.documentView else {
            print("FAIL scroll view unavailable")
            exit(1)
        }
        let height = doc.frame.height-scroll.contentView.bounds.height
        check(height > 19000,"500 rows laid out")
        var times = [Double]()
        var maxY = 0.0
        for frame in 0...250 {
            let start = uptime()
            scroll.contentView.scroll(to:NSPoint(x:0,y:Double(frame)*height/250))
            scroll.reflectScrolledClipView(scroll.contentView)
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            runLoop(0.001)
            maxY = max(maxY,scroll.contentView.bounds.minY)
            times.append((uptime()-start)*1000)
        }
        times.sort()
        check(maxY > 19000,"scroll distance")
        print(String(format:"Scroll500 distance %.0f pt, 251 offscreen steps, median %.2f ms, p95 %.2f ms, max %.2f ms",maxY,times[125],times[238],times.last!))
        window.close()
    }
}

extension Interaction {
    static func windowSizing() {
        let model = Demo.model("home")
        let window = DashboardWindow(model:model)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let minimum = NSSize(width:720,height:640)
        let original = window.frame
        func verify(_ expected: NSSize) {
            runLoop(0.12)
            check(window.minSize == minimum && window.contentMinSize == minimum,"minimum after hosting layout")
            check(window.frame.size == expected && window.contentView?.subviews.first?.bounds.size == expected,"window and host size")
        }
        verify(original.size)
        let reported = NSSize(width:761,height:849)
        window.setFrame(NSRect(origin:original.origin,size:reported),display:true)
        verify(reported)
        window.setFrame(NSRect(origin:original.origin,size:NSSize(width:580,height:490)),display:true)
        verify(minimum)
        window.setFrame(original,display:true)
        window.setContentSize(NSSize(width:650,height:540))
        verify(minimum)
        window.setFrame(original,display:true)
        verify(original.size)
        // Process real AppKit live edge tracking, scoped to the test window.
        let host = window.contentView!.subviews.first as! DashboardHost
        func verifyEdges() {
            let w = host.bounds.width
            let split = Layout(width:w,height:host.bounds.height).split
            func ink(_ x: Double,_ y: Double,_ width: Double,_ height: Double,_ name: String) {
                let box = NSRect(x:x,y:y,width:width,height:height)
                let bitmap = host.bitmapImageRepForCachingDisplay(in:box)!
                host.cacheDisplay(in:box,to:bitmap)
                for row in 0..<bitmap.pixelsHigh {
                    for col in 0..<bitmap.pixelsWide {
                        if bitmap.colorAt(x:col,y:row)!.brightnessComponent > 0.45 { return }
                    }
                }
                check(false,"missing "+name+" at "+String(Int(w)))
            }
            ink(32,81,62,42,"speed")
            ink(64,split+52,60,18,"watch")
            ink(w-32-Layout(width:w,height:640).blocked,58,30,22,"blocked")
            ink(w-86,11,22,28,"delay")
            ink(w-53,11,25,28,"details")
            ink(w-71,split+52,39,18,"usage")
        }
        window.setContentSize(NSSize(width:1140,height:850))
        verify(NSSize(width:1140,height:850))
        var liveFrames = 0
        let observer = NotificationCenter.default.addObserver(forName:NSWindow.didResizeNotification,
            object:window,queue:.main) { _ in
                MainActor.assumeIsolated {
                    guard window.inLiveResize else { return }
                    check(host.bounds.width == window.frame.width && host.bounds.width >= 720,"live width")
                    liveFrames += 1
                }
            }
        defer { NotificationCenter.default.removeObserver(observer) }
        for target in [1000,900,860,800,760,700,760,800,860,900,1000,1140] {
            let width = window.frame.width
            func event(_ type: NSEvent.EventType, _ step: Int) -> NSEvent {
                let x = width-1+(Double(target)-width)*Double(step)/4
                return NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:425),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:window.windowNumber,context:nil,eventNumber:step+1,clickCount:1,pressure:1)!
            }
            for step in 1...4 { NSApp.postEvent(event(.leftMouseDragged,step),atStart:false) }
            NSApp.postEvent(event(.leftMouseUp,4),atStart:false)
            NSApp.sendEvent(event(.leftMouseDown,0))
            verify(NSSize(width:max(720,target),height:850))
            verifyEdges()
        }
        check(liveFrames >= 12,"resize notifications")
        print("PASS DashboardWindow setFrame, setContentSize, live edge 1140->760->720->760->1140, \(liveFrames) frames, 6 regions")
    }
    static func controls() {
        let model = Demo.model("home")
        let size = NSSize(width:1140,height:740)
        let window = DashboardWindow(model:model)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        let host = window.contentView!.subviews.first as! DashboardHost
        window.setContentSize(size)
        window.makeKeyAndOrderFront(nil)
        host.layoutSubtreeIfNeeded()
        runLoop(0.1)
        func click(_ x: Double,_ y: Double) {
            func event(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:size.height-y),modifierFlags:[],
                                   timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                                   eventNumber:1,clickCount:1,pressure:1)!
            }
            let down = event(.leftMouseDown)
            NSApp.postEvent(event(.leftMouseUp),atStart:true)
            host.mouseDown(with:down)
            while let up = NSApp.nextEvent(matching:.leftMouseUp,until:Date(),inMode:.default,dequeue:true) {
                host.mouseUp(with:up)
            }
            runLoop(0.17)
        }
        check(host.bounds.size == size,"window sizing")
        func movePointer(_ x: Double, _ y: Double) {
            let event = NSEvent.mouseEvent(with:.mouseMoved,location:NSPoint(x:x,y:size.height-y),modifierFlags:[],
                                           timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                                           eventNumber:2,clickCount:0,pressure:0)!
            host.mouseMoved(with:event)
        }
        movePointer(724,206)
        check(model.timeCursor == model.traffic.history.points[96].time,"native chart event")
        movePointer(706,77)
        check(model.preview == .nodes([Demo.singapore]) && model.timeCursor == nil,"native node event")
        movePointer(387,64)
        check(model.preview == nil,"native leave")
        let fixed = model.traffic.order
        movePointer(575,78)
        model.traffic.order.reverse()
        movePointer(721,75)
        check(model.frozen == fixed && model.preview == .nodes([Demo.singapore]),"node preview frozen")
        model.traffic.order = fixed
        movePointer(387,64)
        var times = [Double]()
        for p in model.traffic.history.points {
            let start = uptime()
            movePointer(32+1076*p.time/300,250)
            check(model.timeCursor == p.time && model.selectedPoint?.total == p.total,"pointer sample")
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            runLoop(0.001)
            times.append((uptime()-start)*1000)
        }
        times.sort()
        print(String(format:"PASS nativePointer151, median %.2fms p95 %.2fms max %.2fms",times[75],times[143],times.last!))
        movePointer(387,64)
        check(model.timeCursor == nil && model.preview == nil,"return now")
        click(730,621)
        check(model.focus == .item(.app("Terminal")),"click app")
        click(411,315)
        check(model.focus == nil,"click blank")
        click(730,621)
        click(850,721)
        check(model.focus == nil,"click blank in lower panel")
        movePointer(573,81)
        click(573,81)
        check(model.focus == .nodes([Demo.japan]),"click node")
        movePointer(573,81)
        click(573,81)
        check(model.focus == nil,"click again")
        click(135,554)
        check(model.focus == .item(.host(Demo.first)) && model.watches[0].change == nil,"click watch")
        key(53,model)
        click(1100,26)
        check(model.details,"open details")
        func headerPixels() -> Data {
            runLoop(0.08)
            let crop = NSRect(x:32,y:110,width:22,height:30)
            let b = host.bitmapImageRepForCachingDisplay(in:crop)!
            host.cacheDisplay(in:crop,to:b)
            return b.representation(using:.png,properties:[:])!
        }
        let idle = headerPixels()
        click(43,125)
        let up = headerPixels()
        click(43,125)
        let down = headerPixels()
        click(908,125)
        check(idle != up && up != down && down != idle,"app sort arrows")
        print("PASS appHeader hidden click ascending descending")
        click(300,161)
        check(model.expanded != nil,"click expand")
        click(1100,26)
        check(!model.details,"close details")
        let photo = Connection(id:"103",metadata:.init(host:"archive.example",process:"照片服务"),
                               download:0,upload:0,chains:[direct])
        model.traffic.rows.append(Line(connection:photo,speed:Pair(),age:1))
        model.traffic.rows.append(Demo.row(102,host:"chatbox.example",app:0,node:Demo.japan,speed:0,mb:2,minutes:3))
        click(528,518)
        check(model.page.isSearch,"open add")
        runLoop(0.28)
        if let editor = window.firstResponder as? NSTextView {
            let defaultRange = NSRange(location:NSNotFound,length:0)
            func snapshot(_ name: String) {
                runLoop(0.06)
                // Compare the actual updated rows against a fresh SwiftUI tree
                // initialized with the same query. This catches stale lazy-row identity.
                let expected = DashboardHost(rootView:Dashboard(model:model))
                let referenceWindow = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
                referenceWindow.isReleasedWhenClosed = false
                referenceWindow.contentView = expected
                referenceWindow.setContentSize(size)
                expected.layoutSubtreeIfNeeded()
                runLoop(0.04)
                func bitmap(_ v: NSView) -> Data {
                    let crop = NSRect(x:590,y:536,width:530,height:180)
                    let b = v.bitmapImageRepForCachingDisplay(in:crop)!
                    v.cacheDisplay(in:crop,to:b)
                    return b.representation(using:.png,properties:[:])!
                }
                let actual = bitmap(host), fresh = bitmap(expected)
                if actual != fresh {
                    try? actual.write(to:URL(fileURLWithPath:".build/updated-rows.png"))
                    try? fresh.write(to:URL(fileURLWithPath:".build/fresh-rows.png"))
                }
                check(actual == fresh,"rendered candidates "+name)
                referenceWindow.close()
                if name == "key-mark" {
                    check(model.search == "zhao" && model.candidates.isEmpty,"marked text")
                } else if name == "key-commit" {
                    check(model.search == "照片" && model.candidates.contains { $0.id == .app("照片服务") },"Chinese commit")
                } else {
                    check(model.candidates.allSatisfy { ($0.id == Monitor.gptID ? "GPT ChatGPT OpenAI" : $0.id.name).localizedCaseInsensitiveContains(model.search) },"typed filter")
                }
            }
            for (i,ch) in "ChatBox".enumerated() {
                editor.insertText(String(ch),replacementRange:defaultRange)
                snapshot("key-\(i)")
            }
            check(model.search == "ChatBox" && model.candidates.map(\.id) == [.host("chatbox.example")],"final English candidate")
            editor.selectAll(nil)
            editor.setMarkedText("zhao",selectedRange:NSRange(location:4,length:0),replacementRange:defaultRange)
            snapshot("key-mark")
            editor.insertText("照片",replacementRange:defaultRange)
            snapshot("key-commit")
            editor.selectAll(nil)
            editor.insertText("keyboard.example",replacementRange:defaultRange)
            runLoop()
            check(model.search == "keyboard.example","typed into focused field")
            key(36,model)
            check(model.contains(.host("keyboard.example")),"keyboard field submit")
        } else { check(false,"missing text editor") }
        window.close()
        print("PASS syntheticWindowControls 7 typed frames + marked + committed text")
    }
}

extension Interaction {
    static func identity() {
        let base = InstalledApp(path:"/Apps/Example.app",signature:Signature(team:"team",identifier:"dev.sample.app"))
        let peer = InstalledApp(path:"/Other/Second.app",signature:Signature(team:"team",identifier:"dev.other.app"))
        let target = Signature(team:"team",identifier:"dev.sample.app.helper")
        check(InstalledApp.match(target,in:[base,peer])?.path == base.path,"privileged helper")
        check(!InstalledApp.acceptsRunningApp("/Demo/.services/Accessory.app",accessory:true),"hidden accessory excluded")
        check(InstalledApp.acceptsRunningApp("/Other/Example.app",accessory:false),"alternate installation")
        check(InstalledApp.match(Signature(team:"team",identifier:"dev.test"),in:[base,peer]) == nil,"ambiguous")
        check(InstalledApp.match(Signature(),in:[base,peer]) == nil,"unsigned tool")
        check(IdentityResolver.readable("1.2.3",signature:Signature(identifier:"dev.example.orbit-tool"),related:base) == "Orbit Tool","versioned CLI")
        check(IdentityResolver.readable("dev.sample.helper",signature:target,related:base) == base.name,"helper name")
        check(Icons.load("/System/Library/ExampleService") == nil && Icons.load("/Demo/NoIcon.app") == nil,"system service / missing icon")
        check(Demo.rows(1)[0].connection.bundlePath == "/Applications/Safari.app","outer app")
        print("PASS iconTeam prefix tie unsignedCLI versionName systemService privilegedHelper noIcon")
    }

    static func follow() throws {
        let c = Connection(id:"test",metadata:.init(host:"media.example",process:"Example"),
                           download:0,upload:0,chains:[Demo.japan])
        let local = Connection(id:"local",metadata:.init(host:"asset.example",process:"Private"),
                               download:0,upload:0,chains:[direct])
        let sample = Sample(downloadTotal:1024,uploadTotal:0,connections:[c,local])
        let monitor = Monitor(source:{ sample },initial:"seed.example",probe:{ name in
            Thread.sleep(forTimeInterval:0.06)
            return name == "seed.example" ? Finding() : Finding(route:Route(node:Demo.japan,rule:"Mock"),location:Demo.sg)
        })
        monitor.start()
        let deadline = uptime()+2
        while monitor.traffic.rows.isEmpty && uptime() < deadline { runLoop(0.01) }
        check(monitor.traffic.rows.count == 2,"first synthetic sample before app follow")
        let start = uptime()
        monitor.add(.app("Example"))
        check(monitor.exits(.app("Example")).first?.1 == .pending,"loading app")
        while uptime()-start < 10 && monitor.exits(.app("Example")).first?.1.location == nil { runLoop(0.02) }
        check(monitor.exits(.app("Example")).first?.1 == .measured(Demo.sg),"app in ten seconds")
        check(monitor.evidence.region(Demo.japan) == "SG","measured region overrides node")
        print(String(format:"PASS watchedApp measured in %.2fs (fixture)",uptime()-start))
        monitor.add(.app("Private"))
        check(monitor.exits(.app("Private")).first?.1 == .local && !monitor.queue.busy("asset.example"),"direct")
        monitor.accept(Sample(downloadTotal:1024,uploadTotal:0),time:uptime())
        check(monitor.exits(.app("Example")).first?.1.location == Demo.sg && monitor.exits(.app("Private")).first?.1 == .local,"inactive retains results")
        monitor.stop()
    }
}

extension Interaction {
    static func inspection() {
        let model = Demo.model("home")
        let points = model.traffic.history.points
        let original = model.traffic.order
        let groups = model.traffic.groups
        for p in points {
            let time = Chart.nearest(time:p.time,in:points)
            model.inspect(time)
            check(model.selectedPoint?.total == p.total && model.selectedPoint?.rejected == p.rejected,"synchronized header")
            for group in groups.dropLast() {
                check(model.selectedPoint?.share(group,focus:nil).down == p.value(group.focus).down,"synchronized node")
            }
        }
        model.inspect(points[96].time)
        model.traffic.order.reverse()
        model.traffic.history.points.append(Point(time:302,segment:0,total:Pair(down:70,up:2),rejected:313))
        model.traffic.now = 302
        check(model.selectedPoint?.rejected == 205 && model.selectedPoint?.total.up == 650*kilobyte,"new sample stable")
        check(model.frozen == original,"frozen order")
        key(123,model)
        check(model.timeCursor == points[95].time,"left")
        key(124,model)
        check(model.timeCursor == points[96].time,"right")
        key(53,model)
        check(model.timeLabel == "现在" && model.selectedPoint?.rejected == 313,"escape cursor")
        let node = Focus.nodes([Demo.singapore])
        model.previewNode(node,entering:true)
        check(model.preview == node && model.focus == nil && points[96].value(model.preview).down == 120*kilobyte,"preview")
        model.previewNode(node,entering:false)
        check(model.preview == nil && model.frozen == nil,"leave node")
        print("PASS sync151 rawDownUpHits shares preview freezeDuringSample arrows Esc")
    }
}

extension Interaction {
    static func presentation() {
        let model = Demo.model("home")
        let raw = "WeChat"
        let title = model.traffic.displayName(raw)
        let path = Demo.paths[4]
        if FileManager.default.fileExists(atPath:path) {
            let finder = FileManager.default.displayName(atPath:path)
            check(title == finder || title+".app" == finder,"Finder name")
        }
        model.showAdd()
        for query in [title,"wechat"] {
            model.search = query
            check(model.candidates.contains { $0.id == .app(raw) },"candidate native and localized")
            let found = Column.app.ordered(model.traffic.rows,query:query,ascending:true)
            check(!found.isEmpty && found.allSatisfy { $0.connection.process == raw },"details native and localized")
        }
        let subject = Subject.app(raw)
        let watch = Watch(id:subject)
        let card = Activity.snapshot(Sample(downloadTotal:0,uploadTotal:0,connections:model.traffic.rows.map(\.connection)),
                                     day:Activity.demo.day,watches:[watch])
        check(card.items.first?.name == title && card.items.first?.id == watch.linkToken,"widget display and token")
        model.select(.item(subject))
        check(model.focus?.app == raw && model.traffic.icons[raw] == path,"identity unchanged")
        check(AppDisplay.name("..Orbit",path:nil) == "Orbit","leading dots")
        check(AppDisplay.name("example-cli",path:Demo.paths[2]) == "example-cli","borrowed icon")
        let link = Demo.paths[0], target = URL(fileURLWithPath:link).resolvingSymlinksInPath().path
        for mono in [false,true] {
            let icon = Icons.load(link,monochrome:mono)
            guard let bytes = icon?.tiffRepresentation else { check(false,"missing icon"); return }
            check(bytes == Icons.load(target,monochrome:mono)?.tiffRepresentation,"resolved icon pixels")
        }
        print("PASS Finder names, raw keys, search aliases, widget token, dotted names, CLI, resolved color and mono icons")
    }
}
