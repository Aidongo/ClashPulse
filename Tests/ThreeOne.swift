import AppKit
import SwiftUI

@MainActor enum Demo31 {
    static let us = "洛杉矶 02"
    static let usIP = Location(ip:"198.51.100.27",region:"US")
    static let id = Subject.group("synthetic-gpt")
    static func model(_ state: String) -> Monitor {
        let model = Demo.model("home")
        let group = Watch(id:id,groupName:"GPT",members:[.host("chat.example"),.app("Terminal"),.host("files.example")],
                          expected:.node(Demo.japan),reference:[Demo.jp],reminders:true)
        model.watches = [group,Watch(id:.host("git.example"),last:[Location(ip:"",region:direct)],nodes:[direct]),
                         Watch(id:.app("Terminal"),last:[Demo.jp,Demo.sg],nodes:[Demo.japan,Demo.singapore])]
        model.day = Activity.demo.day
        let wrong = !["home","settings","same","ip-change","idle","unavailable"].contains(state)
        let actualNode = state == "same-country" ? "东京 07" : wrong ? us : Demo.japan
        let actualIP = state == "same-country" ? Location(ip:"203.0.113.29",region:"JP") : wrong ? usIP : Demo.jp
        var rows = [Line]()
        for i in 0..<6 {
            let host = i < 4 ? "chat.example" : i == 4 ? "shell.example" : "files.example"
            let node = i == 5 ? Demo.japan : actualNode
            var row = Demo.row(i,host:host,app:i == 4 ? 2 : 0,node:node,speed:30,mb:8,minutes:2)
            var c = row.connection; c.groupIDs = [id.name]
            row = Line(connection:c,speed:row.speed,age:row.age)
            rows.append(row)
            model.evidence.hosts[host] = Finding(route:Route(node:node,rule:"Match"),location:node == Demo.japan ? Demo.jp : actualIP)
        }
        if state == "multiple" {
            var connection = rows[4].connection; connection.chains = [direct]
            rows[4] = Line(connection:connection,speed:rows[4].speed,age:rows[4].age)
            model.evidence.hosts[connection.host] = Finding(route:Route(node:direct,rule:"Match"))
        }
        rows.append(Demo.row(90,host:"git.example",app:0,node:direct,speed:10,mb:2,minutes:2))
        model.traffic.rows = rows
        model.traffic.groupNames[id.name] = "GPT"
        model.traffic.order = wrong ? [actualNode,Demo.japan] : [Demo.japan,Demo.singapore]
        model.catalog = [Demo.japan,Demo.singapore,us,"东京 07"]
        var flows = rows.map(\.connection)
        var locations = Dictionary(rows.map { ($0.id,$0.connection.node == Demo.japan ? Demo.jp : actualIP) },uniquingKeysWith:{ _,b in b })
        if state == "ip-change" {
            locations = Dictionary(rows.map { ($0.id,Location(ip:"203.0.113.29",region:"JP")) },uniquingKeysWith:{ _,b in b })
        }
        if state == "unverified" { model.watches[0].expected = .ip(Demo.jp.ip); locations = [:] }
        if state == "missing" { model.watches[0].expected = .node("东京 99") }
        if state == "multiple" {
            flows[4].chains = [direct]; locations[flows[4].id] = nil
        }
        let date = model.day.last.addingTimeInterval(120)
        model.routing.update(watches:model.watches,flows:flows,online:true,nodes:model.catalog,measurements:[],locations:locations,
                             time:300,date:date,calendar:.current)
        if state == "idle" || state == "unavailable" {
            model.routing.update(watches:model.watches,flows:[],online:state != "unavailable",nodes:model.catalog,measurements:[],
                                 time:302,date:date.addingTimeInterval(2),calendar:.current)
            if state == "unavailable" { model.traffic.online = false }
        }
        for i in model.traffic.history.points.indices {
            var point = model.traffic.history.points[i]
            let bytes = 100*kilobyte+(point.values[.item(.app("Terminal"))]?.down ?? 0)*0.5
            point.values[.item(id)] = Pair(down:i == model.traffic.history.points.count-1 ? 180*kilobyte : bytes)
            point.shares[id] = [Demo.japan:Share(down:wrong ? 30*kilobyte : 180*kilobyte,count:wrong ? 1 : 6)]
            if wrong { point.shares[id]?[actualNode] = Share(down:state == "multiple" ? 120*kilobyte : 150*kilobyte,count:state == "multiple" ? 4 : 5) }
            if state == "multiple" { point.shares[id]?[direct] = Share(down:30*kilobyte,count:1) }
            if wrong && point.time >= 226 { point.wrong = [id] }
            point.date = date.addingTimeInterval(point.time-300)
            model.traffic.history.points[i] = point
        }
        if ["wrong","same-country","multiple","missing"].contains(state) { model.navigate(.item(id)) }
        if state == "settings" {
            var usage = NodeUsage()
            let start = Calendar.current.startOfDay(for:date).addingTimeInterval(-86400)
            for i in 0..<100 {
                usage.record(nodes:[i < 8 ? us : Demo.japan],at:start.addingTimeInterval(Double(i < 60 ? i*60 : 86400+(i-60)*60)),calendar:.current)
            }
            model.routing.records.usage[group.linkToken] = usage
            model.navigate(.baseline(group.id))
        }
        model.rate = model.traffic.current?.total ?? Pair()
        return model
    }
}

struct NotificationPreview: View {
    let text: NoticeText
    var body: some View {
        HStack(alignment:.top,spacing:12) {
            Image(nsImage:NSImage(contentsOfFile:"Docs/设计稿/图标/icon-1024.png")!).resizable().frame(width:38,height:38)
            VStack(alignment:.leading,spacing:5) {
                HStack { Text(text.title).font(.system(size:14,weight:.semibold)); Spacer(); Text("现在").font(.system(size:11)).foregroundStyle(Ink.sub) }
                Text(text.body).font(.system(size:13)).foregroundStyle(Ink.sub).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.foregroundStyle(Ink.main).padding(16).frame(width:400)
            .background(Color(hex:0x252831),in:RoundedRectangle(cornerRadius:18))
            .overlay(RoundedRectangle(cornerRadius:18).stroke(.white.opacity(0.2),lineWidth:1))
    }
}

extension Interaction {
    static func statusLoop() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let app = App()
        defer { app.removeTestStatus() }
        app.statusFixture(wrong:false,online:true)
        let button = app.statusButton!
        button.appearance = NSAppearance(named:.aqua)
        runLoop(0.6)
        check(app.testStatusVisible && button.window != nil && button.toolTip == "Clash Pulse 测试","A20 attached visible status button with test tooltip")
        func stable(_ name: String, wrong: Bool, online: Bool) {
            let draws = app.statusDrawCount, reloads = app.widgetReloadCount
            let image = button.image
            for _ in 0..<20 { app.statusFixture(wrong:wrong,online:online); app.testWidgetRefresh(); runLoop(0.5) }
            print("A20 visible stable10",name,"draws",app.statusDrawCount-draws,"reloads",app.widgetReloadCount-reloads)
            check(app.statusDrawCount == draws && app.widgetReloadCount == reloads && button.image === image,"A20 visible stable10 "+name+" zero assignments and reloads")
        }
        func appearance(_ value: NSAppearance.Name, draws: Int) {
            let before = app.statusDrawCount, reloads = app.widgetReloadCount
            button.appearance = NSAppearance(named:value)
            runLoop(0.4)
            print("A20 local appearance",value.rawValue,"draws",app.statusDrawCount-before,"reloads",app.widgetReloadCount-reloads)
            check(app.statusDrawCount-before == draws && app.widgetReloadCount == reloads,"A20 local appearance redraw count without widget refresh")
        }
        check(button.image?.isTemplate == true,"A20 normal is template")
        stable("normal",wrong:false,online:true)
        appearance(.darkAqua,draws:0)
        app.statusFixture(wrong:true,online:true); runLoop(0.2)
        check(button.image?.isTemplate == false,"A20 wrong is colored")
        stable("wrong",wrong:true,online:true)
        appearance(.aqua,draws:1)
        appearance(.aqua,draws:0)
        app.statusFixture(wrong:false,online:false); runLoop(0.2)
        check(button.image?.isTemplate == true && button.alphaValue == 0.35,"A20 offline is dimmed template")
        stable("offline",wrong:false,online:false)
        appearance(.darkAqua,draws:0)
        let reloads = app.widgetReloadCount
        app.monitor.watches[0].groupName = "改名测试组"
        for _ in 0..<20 { app.testWidgetRefresh() }; runLoop(0.2)
        check(app.widgetReloadCount == reloads+1,"A20 changed watch coalesces to one refresh")
        for _ in 0..<20 { app.testWidgetRefresh() }; runLoop(0.2)
        check(app.widgetReloadCount == reloads+1,"A20 unchanged widget content never refreshes")
        app.monitor.watches[0].mutedUntil = Date().addingTimeInterval(200)
        app.testWidgetRefresh(); runLoop(0.2)
        check(app.widgetReloadCount == reloads+1,"A20 nonvisual changes do not reload the widget")
        print("PASS A20 visible status normal/wrong/offline each10s; local appearance wrong1 template0; widget coalescing and content dedup")
    }
    static func runtimeModes() {
        var calls = [Double]()
        let model = Monitor(source:{
            calls.append(uptime())
            let amount = Double(calls.count)*4096
            let row = Connection(id:"fixture",metadata:.init(host:"runtime.example",process:"Fixture"),download:amount,upload:0,chains:[Demo.japan])
            return Sample(downloadTotal:amount,uploadTotal:amount/4,connections:[row])
        })
        let watch = Watch(id:.group("runtime"),groupName:"测试组",members:[.host("runtime.example")],expected:.node(Demo.japan))
        model.watches = [watch]
        model.start(); runLoop(4.8)
        check(calls.count >= 3 && !model.traffic.history.points.isEmpty,"dashboard2 live timer")
        model.surface(dashboard:false,panel:false); runLoop(0.1)
        let closed = calls.count
        check(model.traffic.history.points.isEmpty && model.traffic.closed.isEmpty,"background no chart")
        runLoop(12.2)
        check(calls.count == closed+1 && calls.last!-calls[calls.count-2] >= 9.8,"background10 real timer")
        model.reduced = true; model.reschedule(); runLoop(0.1)
        let reduced = calls.count
        runLoop(2.1); check(calls.count == reduced && model.policy?.connections == 30,"reduced30 no short wake")
        model.surface(dashboard:false,panel:true); runLoop(4.8)
        check(calls.count >= reduced+3 && model.rate.total > 0 && model.traffic.history.points.isEmpty,"panel2 rate without chart")
        let opened = uptime()
        model.surface(dashboard:true,panel:false); runLoop(0.1)
        check(model.traffic.history.points.isEmpty,"reopen starts a fresh chart baseline")
        runLoop(2.6)
        check(model.traffic.history.points.allSatisfy { $0.time >= opened },"reopened chart contains no background period")
        model.remove(watch.id); model.surface(dashboard:false,panel:false); runLoop(0.1)
        let quiet = calls.count
        runLoop(2.1); check(calls.count == quiet && model.policy?.connections == 300 && model.probeCount == 0,"no-groups300 no probes")
        model.sleeping = true; model.reschedule(); runLoop(1)
        check(calls.count == quiet && model.policy == nil,"sleep stops")
        model.stop()
        print("PASS A10 A11 F2 actual timers dashboard2 panel2 background10 reduced30 quiet300 sleep no-chart panel-rate no-external-probes")
    }
    static func threeOne() throws {
        try groupBehavior()
        try revisionEight()
        try actualStatusButtons()
        let folder = URL(fileURLWithPath:".build/acceptance")
        var index = ["# 3.1 实际渲染截图","","全部使用虚构数据。看板、设置、菜单面板、组件来自产品共用视图，2 倍渲染。系统通知预览使用产品同一文案生成器，但不代表系统通知已实际送达；菜单栏背景和系统时间为测试绘制。","","| 文件 | 像素 | 内容 |","| --- | --- | --- |"]
        func dashboard(_ state: String,_ filename: String,_ caption: String,width: Double = 1140,height: Double = 740,sheet: Bool = false) throws {
            let model = Demo31.model(state)
            let window = ZStack(alignment:.topLeading) {
                Dashboard(model:model)
                HStack(spacing:8) { ForEach([0xFF5F57,0xFEBC2E,0x28C840],id:\.self) { Circle().fill(Color(hex:$0)).frame(width:12,height:12) } }.padding(18)
            }.frame(width:width,height:height)
            if sheet {
                let body = VStack(spacing:14) {
                    window.clipShape(RoundedRectangle(cornerRadius:11)).overlay(RoundedRectangle(cornerRadius:11).stroke(.white.opacity(0.1),lineWidth:1))
                    Text(caption+"，示例使用虚构数据").face(12)
                }.frame(width:1240,height:880).background(Color(hex:0x26282C))
                try png(body,filename,size:CGSize(width:1240,height:880))
                index.append("| [\(filename)](\(filename).png) | 2480 × 1760 | \(caption) |")
            } else {
                try png(window,filename,size:CGSize(width:width,height:height))
                index.append("| [\(filename)](\(filename).png) | \(Int(width*2)) × \(Int(height*2)) | \(caption) |")
            }
            if state == "settings" {
                let bitmap = NSBitmapImageRep(data:try Data(contentsOf:folder.appendingPathComponent(filename+".png")))!
                // Check the selected control inside the new pane. A modal or
                // dimmer would also alter the first quarter of the dashboard.
                let x = sheet ? 50 : 0, y = sheet ? 55 : 0
                var ink = 0, selected = 0
                let split = Int(Layout(width:width,height:height).split)
                for row in ((y+split)*2)..<((y+Int(height)-10)*2) {
                    for col in ((x+Int(width/2))*2)..<((x+Int(width))*2) {
                        guard let c = bitmap.colorAt(x:col,y:row)?.usingColorSpace(.deviceRGB) else { continue }
                        if c.redComponent > 0.4 { ink += 1 }
                        if c.blueComponent > 0.65 && c.blueComponent-c.redComponent > 0.24 { selected += 1 }
                    }
                }
                check(ink > 500 && selected > 10 && model.page == .baseline(Demo31.id),"inline settings content and selected checkmark actually rendered at \(Int(width))")
                print("PASS inline settings rendered",Int(width),ink,"checkmark",selected)
            }
        }
        try dashboard("home","3.1-01-首页","今日流量与组",sheet:true)
        try dashboard("wrong","3.1-02-走错出口","点选走错的 GPT 组",sheet:true)
        try dashboard("settings","3.1-03-设置组","基准与常用推荐",sheet:true)
        try png(Gallery(),"3.1-05-桌面组件",size:CGSize(width:900,height:880))
        index.append("| [3.1-05-桌面组件](3.1-05-桌面组件.png) | 1800 × 1760 | 大号组件和单色预览 |")
        for state in ["same","wrong","ip-change","unverified","idle","unavailable","same-country","multiple","missing"] {
            try dashboard(state,"3.1-状态-"+state,state)
        }
        try dashboard("home","3.1-720x640","最小窗口",width:720,height:640)
        try dashboard("settings","3.1-设置-720x640","最小窗口设置",width:720,height:640)
        let normal = Demo31.model("home"), wrong = Demo31.model("wrong")
        let work = Watch(id:.group("synthetic-work"),groupName:"工作",members:[.host("git.example")],expected:.node(direct))
        for model in [normal,wrong] {
            model.watches.append(work); model.traffic.groupNames[work.id.name] = work.title
            model.system.setLogin(true)
            model.routing.update(watches:[work],flows:model.traffic.rows.map(\.connection),online:true,nodes:nil,measurements:[],time:302,date:model.day.last,calendar:.current)
        }
        let first = wrong.watches[0]
        let notice = RouteNotice(id:first.id,token:first.linkToken,name:first.title,expected:first.expected!,result:wrong.routing.results[first.id]!)
        var directNotice = notice.result; directNotice.wrong = [ActualExit(node:direct,location:nil)]
        let directCopy = RouteNotice(id:first.id,token:first.linkToken,name:first.title,expected:first.expected!,result:directNotice)
        let second = RouteNotice(id:.group("work"),token:"work",name:"工作",expected:.node(Demo.japan),result:notice.result)
        let menus = ZStack(alignment:.topLeading) {
            Color(hex:0x414E6B)
            ForEach([false,true],id:\.self) { bad in
                let x = bad ? 410.0 : 60.0
                HStack { Spacer(); PulseMark(wrong:bad).foregroundStyle(.white).frame(width:24,height:24); Text("12月23日 周三　14:34").font(.system(size:13)).foregroundStyle(.white) }
                    .padding(.horizontal,12).frame(width:320,height:30).background(.black.opacity(0.4),in:RoundedRectangle(cornerRadius:7)).offset(x:x,y:60)
                PulsePanel(model:bad ? wrong : normal,system:normal.system,open:{},quit:{})
                    .clipShape(RoundedRectangle(cornerRadius:12)).offset(x:x,y:98)
            }
            VStack(spacing:12) {
                NotificationPreview(text:NoticeText([notice]))
                NotificationPreview(text:NoticeText([directCopy]))
                NotificationPreview(text:NoticeText([notice,second]))
                Text("通知文案预览，实际系统送达待 Arbin 授权确认").face(12,.regular,.white.opacity(0.7))
            }.offset(x:780,y:60)
            HStack(spacing:20) {
                ForEach([false,true],id:\.self) { light in
                    ForEach(0..<3) { state in
                        let name = "3.1-真实菜单栏-"+(light ? "浅色-" : "深色-")+["正常","走错","无法监测"][state]+".png"
                        Image(nsImage:NSImage(contentsOfFile:".build/acceptance/"+name)!).resizable().interpolation(.none)
                            .frame(width:56,height:44).padding(18).background(light ? Color.white : Color(hex:0x222632),in:RoundedRectangle(cornerRadius:12))
                    }
                }
            }.offset(x:60,y:585)
            Text("真实 NSStatusItem 按钮放大：深色和浅色背景，各含正常、走错、无法监测").face(12,.regular,.white.opacity(0.7)).offset(x:60,y:690)
        }.frame(width:1240,height:760)
        try png(menus,"3.1-04-菜单栏和通知",size:CGSize(width:1240,height:760))
        index.append("| [3.1-04-菜单栏和通知](3.1-04-菜单栏和通知.png) | 2480 × 1520 | 共用面板与图标、通知文案预览 |")
        for light in [false,true] {
            let icons = HStack(spacing:24) {
                ForEach(0..<3) { state in PulseMark(wrong:state == 1,offline:state == 2).foregroundStyle(light ? .black : .white).frame(width:30,height:30) }
            }.padding(24).background(light ? Color.white : Color.black)
            try png(icons,"3.1-图标-"+(light ? "浅色" : "深色"),size:CGSize(width:186,height:78))
        }
        for width in [1140,720] {
            for kind in ["三个出口","滚动底部"] {
                let name = "3.1-A19-"+kind+"-"+String(width)
                index.append("| [\(name)](\(name).png) | \(width*2) × \(width == 1140 ? 1480 : 1280) | A19 三出口五成员、渐隐与底部留白 |")
            }
        }
        index.append("| [3.1-A19-直连顶部列](3.1-A19-直连顶部列.png) | 2280 × 1480 | 直连走错的速度和红色占比条 |")
        for line in index.dropFirst(6) where line.hasPrefix("|") {
            let filename = line.components(separatedBy:"](")[1].components(separatedBy:")")[0]
            let image = NSBitmapImageRep(data:try Data(contentsOf:folder.appendingPathComponent(filename)))!
            check(image.pixelsWide > 0 && image.pixelsHigh > 0,"3.1 screenshot "+filename)
        }
        try index.joined(separator:"\n").write(to:folder.appendingPathComponent("3.1-截图索引.md"),atomically:true,encoding:.utf8)
        print("PASS A2 A6 A7 A14 3.1 five-design renders six-states same-country multiple missing 720 light/dark")
    }

    static func actualStatusButtons() throws {
        let item = NSStatusBar.system.statusItem(withLength:28)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = item.button!
        button.toolTip = "Clash Pulse 测试"
        var report = [String]()
        for dark in [false,true] {
            button.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
            for state in ["正常","走错","无法监测"] {
                button.image = StatusIcon.image(wrong:state == "走错",appearance:button.effectiveAppearance)
                button.alphaValue = state == "无法监测" ? 0.35 : 1
                button.needsDisplay = true
                runLoop(0.03)
                button.displayIfNeeded()
                let bounds = button.bounds
                let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(bounds.width*2),pixelsHigh:Int(bounds.height*2),
                    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                bitmap.size = bounds.size
                button.cacheDisplay(in:bounds,to:bitmap)
                let name = "3.1-真实菜单栏-"+(dark ? "深色-" : "浅色-")+state
                try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/acceptance/"+name+".png"))
                if state == "走错" {
                    var xs = [Double](), ys = [Double]()
                    for y in 0..<bitmap.pixelsHigh {
                        for x in 0..<bitmap.pixelsWide {
                            let color = bitmap.colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)!
                            if color.alphaComponent > 0.6 && color.redComponent > 0.65 && color.greenComponent < 0.48 &&
                                color.redComponent-color.greenComponent > 0.32 && color.blueComponent < 0.55 {
                                xs.append(Double(x)+0.5); ys.append(Double(y)+0.5)
                            }
                        }
                    }
                    check(!xs.isEmpty,"actual status item red pixels")
                    let size = button.image!.size
                    let rect = NSRect(x:bounds.midX-size.width/2,y:bounds.midY-size.height/2,width:size.width,height:size.height)
                    let expectedX = (rect.minX+rect.width*790/900)*2
                    let viewY = button.isFlipped ? rect.minY+rect.height*672/900 : rect.maxY-rect.height*672/900
                    let expectedY = (button.isFlipped ? viewY : bounds.height-viewY)*2
                    let centerX = xs.reduce(0,+)/Double(xs.count), centerY = ys.reduce(0,+)/Double(ys.count)
                    check(abs(centerX-expectedX) <= 1 && abs(centerY-expectedY) <= 1,"red center equals endpoint")
                    check(zip(xs,ys).allSatisfy { hypot($0-expectedX,$1-expectedY) < 5 },"only terminal circle is red")
                    report.append(String(format:"%@ actual button %@: red=(%.2f,%.2f), endpoint=(%.2f,%.2f), pixels=%d",dark ? "dark" : "light",button.isFlipped ? "flipped" : "unflipped",centerX,centerY,expectedX,expectedY,xs.count))
                }
            }
        }
        try report.joined(separator:"\n").write(to:URL(fileURLWithPath:".build/acceptance/菜单栏圆点断言.txt"),atomically:true,encoding:.utf8)
        print("PASS A14 real NSStatusItem light/dark normal/wrong/offline red centroid matches endpoint; removed immediately")
    }

    static func groupBehavior() throws {
        let folder = URL(fileURLWithPath:".build/group-ui-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at:folder) }
        let resumed = Monitor(source:{nil})
        resumed.accept(Sample(downloadTotal:10,uploadTotal:2),time:0)
        resumed.accept(nil,time:2)
        resumed.accept(Sample(downloadTotal:20,uploadTotal:4),time:4)
        check(resumed.routing.graceUntil == 34 && resumed.traffic.current == nil,"reconnect without counter reset starts 30-second grace")
        resumed.accept(Sample(downloadTotal:30,uploadTotal:6),time:6)
        check(resumed.traffic.current != nil,"pre-wake sample")
        resumed.settle()
        resumed.accept(Sample(downloadTotal:300000,uploadTotal:60000),time:8)
        check(resumed.traffic.current == nil,"wake/network change establishes a fresh rate baseline")
        let file = WatchFile(url:folder.appendingPathComponent("watches.plist"))
        let legacy = Watch(id:.host("keep.example"),last:[Demo.jp],change:Demo.sg,nodes:[Demo.japan])
        try file.save([legacy])
        let model = Monitor(file:file,source:{nil})
        check(model.watches.count == 1 && model.watches[0].change == Demo.sg,"3.0 migration unseen retained")
        var widgetRequests = 0
        model.refreshWidgets = { widgetRequests += 1 }
        var draft = Watch(id:.group("editable"),groupName:"编辑组",members:[.host("example.com")])
        model.update(draft); check(model.watches.count == 2 && widgetRequests > 0,"create group refreshes widget without icon severity change")
        draft.expected = .ip("not an ip"); model.update(draft)
        check(model.watches[1].expected == nil && !model.inputError.isEmpty,"invalid IP cannot save")
        draft.expected = .ip("2001:0db8:0:0::1"); model.update(draft)
        check(model.watches[1].expected == .ip("2001:db8::1"),"canonical IPv6 save")
        draft.expected = .node(Demo.japan); model.update(draft)
        check(model.watches[1].expected == .node(Demo.japan),"change baseline")
        draft.expected = nil; model.update(draft)
        check(model.watches[1].expected == nil && model.system.preferences.login,"cancel baseline preserves login choice")
        let saved = file.load()
        check(saved.count == 2 && saved[0].change == Demo.sg && saved[1].members == [.host("example.com")],"new format round trip")
        model.clear(all:false)
        check(file.load().count == 2 && model.ledger.clearedAt != nil,"clear records keeps watches")
        model.clear(all:true)
        check(file.load().isEmpty,"clear all")
        let before = NoticeText([RouteNotice(id:Demo31.id,token:"mock",name:"GPT",expected:.node(Demo.japan),result:RouteResult(status:.wrong,wrong:[ActualExit(node:direct)]))])
        check(before.title == "GPT 走错出口" && before.body == "直连，应为"+Demo.japan,"direct notification copy")
        print("PASS A4 A12 A13 group CRUD invalid IP canonical save expectation cancel clear2 legacy-unseen notification-copy")
    }
}


extension Interaction {
    static func revisionEight() throws {
        let folder = URL(fileURLWithPath:".build/write-check-"+UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:folder) }
        let file = WatchFile(url:folder.appendingPathComponent("watches.plist"))
        let startup = Monitor(file:WatchFile(url:folder.appendingPathComponent("startup/watches.plist")),source:{nil})
        startup.surface(dashboard:false,panel:false)
        let today = Calendar.current.startOfDay(for:Date()).addingTimeInterval(1000)
        let firstTime = uptime()
        startup.accept(Sample(downloadTotal:100,uploadTotal:20),time:firstTime,date:today)
        startup.accept(Sample(downloadTotal:300,uploadTotal:60),time:firstTime+2,date:today.addingTimeInterval(2))
        var startupDisk = LedgerStore(folder:startup.store!.folder).load()!
        let startupWidget = startupDisk.update(Sample(downloadTotal:300,uploadTotal:60),at:today.addingTimeInterval(2))
        check(startupWidget.total == startup.day.total && startupWidget.total == 240,"A1 cold-start first baseline persisted before throttle; widget first-minute total matches")
        startup.clear(all:false,at:today.addingTimeInterval(3))
        startup.accept(Sample(downloadTotal:600,uploadTotal:120),time:firstTime+4,date:today.addingTimeInterval(4))
        startup.accept(Sample(downloadTotal:800,uploadTotal:160),time:firstTime+6,date:today.addingTimeInterval(6))
        var clearedDisk = LedgerStore(folder:startup.store!.folder).load()!
        let clearedWidget = clearedDisk.update(Sample(downloadTotal:800,uploadTotal:160),at:today.addingTimeInterval(6))
        check(clearedWidget.total == startup.day.total && clearedWidget.total == 240,"A1 first baseline after clear persists before throttle")
        print("PASS A1 cold startup and clear establish persisted baseline before throttle; first-minute widget matches host")
        let model = Monitor(file:file,source:{nil})
        let origin = Date(timeIntervalSince1970:1_700_006_400)
        for t in stride(from:0,through:120,by:2) {
            model.accept(Sample(downloadTotal:Double(t)*100,uploadTotal:Double(t)*20),time:Double(t),date:origin.addingTimeInterval(Double(t)))
        }
        check(model.writes.counts["usage.plist"] == 3 && model.writes.counts["records.plist"] == 1,"61 model samples write ledger3 unchanged records1")
        var projected = LedgerStore(folder:folder).load()!
        let sample = Sample(downloadTotal:13000,uploadTotal:2600)
        model.accept(sample,time:130,date:origin.addingTimeInterval(130))
        let day = projected.update(sample,at:origin.addingTimeInterval(130))
        check(day.download == model.day.download && day.upload == model.day.upload,"A1 widget projection matches unflushed host tail")
        model.surface(dashboard:false,panel:false)
        check(model.writes.counts["usage.plist"] == 4 && LedgerStore(folder:folder).load()?.timestamp == origin.addingTimeInterval(130),"close immediately flushes unpersisted ledger")
        model.accept(Sample(downloadTotal:13200,uploadTotal:2640),time:132,date:origin.addingTimeInterval(132))
        model.sleeping = true; model.reschedule()
        check(LedgerStore(folder:folder).load()?.timestamp == origin.addingTimeInterval(132),"sleep immediately flushes ledger")
        model.stop()
        check(LedgerStore(folder:folder).load()?.running == false,"exit writes stopped marker")
        let child = LedgerStore(folder:folder.appendingPathComponent("widget"))
        let continuation = try child.refresh(fetch:{Sample(downloadTotal:15000,uploadTotal:3000)},now:{origin.addingTimeInterval(150)},shared:LedgerStore(folder:folder)).1
        var expected = model.ledger
        let same = expected.update(Sample(downloadTotal:15000,uploadTotal:3000),at:origin.addingTimeInterval(150))
        check(continuation.total == same.total,"A1 widget continues flushed stopped host")
        let incident = Monitor(file:WatchFile(url:folder.appendingPathComponent("incident/watches.plist")),source:{nil})
        incident.watches = [Watch(id:.group("writes"),groupName:"写盘测试",members:[.host("write.example")],expected:.node("OK"))]
        func tick(_ t: Double,_ node: String?) {
            let rows = node.map { [Connection(id:"write",metadata:.init(host:"write.example",process:"Fixture"),download:t*100,upload:0,chains:[$0])] } ?? []
            incident.accept(Sample(downloadTotal:t*100,uploadTotal:0,connections:rows),time:t,date:origin.addingTimeInterval(t))
        }
        tick(0,"A"); tick(2,"A")
        check(incident.store?.read("records.plist",as:RouteRecords.self)?.recent.values.first?.start == origin.addingTimeInterval(2),"incident start immediately persisted")
        tick(4,"A"); tick(14,nil)
        check(incident.store?.read("records.plist",as:RouteRecords.self)?.recent.values.first?.notifiedAt == origin.addingTimeInterval(14),"notification immediately persisted")
        tick(16,"OK"); tick(136,nil)
        check(incident.store?.read("records.plist",as:RouteRecords.self)?.recent.values.first?.end == origin.addingTimeInterval(136),"incident recovery immediately persisted")
        let reopened = Monitor(file:file,source:{nil})
        reopened.persist(time:0,immediate:true)
        check(reopened.writes.counts["records.plist"] == nil && reopened.writes.counts["watches.plist"] == nil,"reopen does not rewrite unchanged records or watches")
        let boundary = Monitor(file:WatchFile(url:folder.appendingPathComponent("boundary/watches.plist")),source:{nil})
        let midnight = Calendar.current.dateInterval(of:.day,for:origin)!.end
        boundary.accept(Sample(downloadTotal:100,uploadTotal:20),time:0,date:midnight.addingTimeInterval(-1))
        boundary.accept(Sample(downloadTotal:200,uploadTotal:40),time:2,date:midnight.addingTimeInterval(1))
        check(LedgerStore(folder:boundary.store!.folder).load()?.timestamp == midnight.addingTimeInterval(1),"midnight immediately persists new day baseline")
        boundary.accept(Sample(downloadTotal:5,uploadTotal:1),time:4,date:midnight.addingTimeInterval(3))
        var reset = LedgerStore(folder:boundary.store!.folder).load()!
        let resetDay = reset.update(Sample(downloadTotal:5,uploadTotal:1),at:midnight.addingTimeInterval(3))
        check(resetDay.total == boundary.day.total && reset.timestamp == midnight.addingTimeInterval(3),"kernel reset immediately persists matching widget baseline")
        print("PASS A1 A12 write counts ledger3 records1 over61samples, dirty tail projection, close/sleep/exit, start/notify/end immediate")

        func frames<V:View>(_ view: V,size: CGSize,scrollTo: String? = nil,capture: String? = nil) -> [String:CGRect] {
            var values = [String:CGRect]()
            let root = ScrollViewReader { proxy in
                view.coordinateSpace(name:"columns").onPreferenceChange(ColumnBounds.self) { values = $0 }
                    .onAppear { if let scrollTo { DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { proxy.scrollTo(scrollTo,anchor:.bottom) } } }
            }.frame(width:size.width,height:size.height)
            let window = NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
            window.isReleasedWhenClosed = false
            let host = NSHostingView(rootView:root)
            window.contentView = host; window.setContentSize(size); host.layoutSubtreeIfNeeded()
            runLoop(scrollTo == nil ? 0.15 : 0.35)
            host.layoutSubtreeIfNeeded(); host.displayIfNeeded()
            if let capture {
                let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*2),pixelsHigh:Int(size.height*2),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                rep.size = size; host.cacheDisplay(in:CGRect(origin:.zero,size:size),to:rep)
                try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/acceptance/"+capture+".png"))
            }
            window.close()
            return values
        }
        var evidence = [String]()
        let multiple = Demo31.model("multiple")
        let directGroup = NodeGroup(names:[direct])
        print("A19 multiple fixture direct shares",multiple.selectedPoint?.share(directGroup,focus:.item(Demo31.id)).count ?? 0)
        let directShare = multiple.selectedPoint!.share(directGroup,focus:.item(Demo31.id))
        check(directShare.count == 1 && directShare.down > 0,"A19 multiple fixture direct row and sampled share agree")
        var sampled = Traffic()
        var directFlow = Connection(id:"direct-fixture",metadata:.init(host:"sample.example",process:"Fixture"),download:0,upload:0,chains:[direct])
        directFlow.groupIDs = [Demo31.id.name]
        sampled.sample(Sample(downloadTotal:0,uploadTotal:0,connections:[directFlow]),time:0)
        directFlow.download = 12000
        sampled.sample(Sample(downloadTotal:12000,uploadTotal:0,connections:[directFlow]),time:2)
        let liveShare = sampled.current!.share(directGroup,focus:.item(Demo31.id))
        check(liveShare.count == 1 && liveShare.down == 6000,"A19 production Traffic.sample already counts direct group activity")
        let directFrames = frames(Dashboard(model:multiple),size:CGSize(width:1140,height:740),capture:"3.1-A19-直连顶部列")
        let bar = directFrames["node:"+direct+":bar"]!
        check(directFrames["node:"+direct+":speed"] != nil && bar.width > 0,"A19 wrong direct column active with speed and bar")
        let bitmap = NSBitmapImageRep(data:try Data(contentsOf:URL(fileURLWithPath:".build/acceptance/3.1-A19-直连顶部列.png")))!
        var red = 0
        for y in Int(bar.minY*2)..<Int(bar.maxY*2) {
            for x in Int(bar.minX*2)..<Int(bar.maxX*2) {
                let color = bitmap.colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)!
                if color.redComponent > 0.65 && color.greenComponent < 0.48 && color.blueComponent < 0.55 && color.redComponent-color.greenComponent > 0.32 { red += 1 }
            }
        }
        check(red > 20,"A19 wrong direct actual header bar is red and not dim")
        print("PASS A19 direct: real sampler count1 speed6000, fixture count1, native column/speed present, red pixels",red)
        for state in ["wrong","same-country"] {
            let fixture = Demo31.model(state)
            check(fixture.routing.results[Demo31.id]?.actual.count == 2 && fixture.watches[0].members?.count == 3,"A19 default fixture really has two exits and three members")
            let f = frames(Dashboard(model:fixture),size:CGSize(width:1140,height:740))
            let last = f["details:members"]!, viewport = f["details:viewport"]!
            print("A19 default common geometry",state,last,viewport)
            check(last.minY >= viewport.minY && last.maxY <= 724.5 && last.height == 36,"A19 default1140x740 two exits three members fully visible with bottom16")
            check(abs(viewport.maxY-740)<0.5 && f["details:fade"] == nil,"A19 fitted details have full viewport and no fade")
            print("PASS A19 default fit",state,"member",last,"bottom gap",740-last.maxY,"no fade")
            evidence.append("default 1140x740 \(state): 2 exits/3 members, last row \(last.minY)...\(last.maxY), bottom gap \(740-last.maxY), no fade")
        }
        for width in [1140.0,720] {
            for state in ["home","wrong","ip-change","same-country"] {
                let fixture = Demo31.model(state)
                let f = frames(Dashboard(model:fixture),size:CGSize(width:width,height:640))
                let flag = fixture.watches.compactMap { f[$0.linkToken+":flag"] }
                let ip = fixture.watches.compactMap { f[$0.linkToken+":ip"] }
                check(flag.count == 3 && ip.count == 3,"all watch columns measured")
                check(flag.allSatisfy { abs($0.maxX-flag[0].maxX) < 0.5 } && ip.allSatisfy { abs($0.maxX-ip[0].maxX) < 0.5 },"A19 watch flag and IP columns aligned")
                check(f["groupGlyph"] == nil && fixture.watches[0].iconApp == "Terminal","group uses first app")
                evidence.append("watch \(Int(width)) \(state): flag right \(flag[0].maxX), address right \(ip[0].maxX), max error <0.5pt")
            }
            let fixture = Demo31.model("wrong")
            fixture.watches[0].members = [.host("chat.example"),.app("Terminal"),.host("files.example"),.host("extra-one.example"),.host("extra-two.example")]
            let longNode = String(repeating:"虚构长节点",count:12)
            let pairs = [("chat.example",longNode),("files.example",Demo.japan),("shell.example",direct)]
            let flows = pairs.enumerated().map { i,pair -> Connection in
                var c = Connection(id:String(i),metadata:.init(host:pair.0,process:i == 2 ? "Terminal" : "Fixture"),download:1,upload:0,chains:[pair.1])
                c.groupIDs = [Demo31.id.name]; return c
            }
            fixture.traffic.rows = flows.map { Line(connection:$0,speed:Pair(down:1),age:1) }
            fixture.traffic.order = [longNode,Demo.japan]
            for index in fixture.traffic.history.points.indices {
                let down = fixture.traffic.history.points[index].value(.item(Demo31.id)).down/3
                fixture.traffic.history.points[index].shares[Demo31.id] = [longNode:Share(down:down,count:1),Demo.japan:Share(down:down,count:1),direct:Share(down:down,count:1)]
            }
            fixture.routing = RouteMonitor()
            fixture.routing.update(watches:fixture.watches,flows:flows,online:true,nodes:nil,measurements:[],
                locations:["0":Location(ip:"2001:db8:1234:5678:90ab:cdef:1234:5678",region:"US"),"1":Demo.jp],time:300,date:fixture.day.last,calendar:.current)
            let height = width == 1140 ? 740.0 : 640.0
            fixture.mute(fixture.watches[0].linkToken)
            let target = "details-bottom-"+fixture.watches[0].linkToken
            let initial = frames(Dashboard(model:fixture),size:CGSize(width:width,height:height),capture:"3.1-A19-三个出口-"+String(Int(width)))
            if width == 720 {
                check(initial["node:"+longNode+":speed"] != nil && initial["node:"+longNode+":expected"] == nil,"speed replaces text labels")
                check(initial["node:"+longNode+":address:2001:db8:1234:5678:90ab:cdef:1234:5678"] != nil && initial["node:"+longNode+":region:US"] != nil,"merged exits show wrong country and address")
            }
            check(fixture.routing.results[Demo31.id]?.actual.count == 3 && fixture.watches[0].members?.count == 5,"A19 overflow fixture really has three exits and five members")
            let fade = initial["details:fade"]!, initialViewport = initial["details:viewport"]!
            check(abs(fade.height-24)<0.5 && abs(fade.maxY-height)<0.5 && abs(initialViewport.maxY-height)<0.5,"A19 overflow fade24 reaches window bottom")
            check(initial["details:content"]!.maxY > initialViewport.maxY,"A19 fixture really overflows")
            evidence.append("overflow \(Int(width))x\(Int(height)): content bottom \(initial["details:content"]!.maxY), viewport bottom \(initialViewport.maxY), fade \(fade.minY)...\(fade.maxY)")
            let f = frames(Dashboard(model:fixture),size:CGSize(width:width,height:height),scrollTo:target,capture:"3.1-A19-滚动底部-"+String(Int(width)))
            for field in ["flag","node","ip"] {
                let rects = ["actual-0","actual-1","actual-2"].compactMap { f["details:"+$0+":"+field] }
                check(rects.count == 3 && rects.allSatisfy { abs($0.minX-rects[0].minX)<0.5 && abs($0.maxX-rects[0].maxX)<0.5 },"A19 detail "+field+" column")
            }
            check(abs(f["details:expected:flag"]!.minX-f["details:actual-0:flag"]!.minX)<0.5 &&
                  abs(f["details:expected:value"]!.minX-f["details:actual-0:node"]!.minX)<0.5,"A19 baseline starts in flag and node columns")
            let last = f["details:members"]!, viewport = f["details:viewport"]!
            check(last.maxY <= height-15.5 && last.maxY <= viewport.maxY && abs(viewport.maxY-height)<0.5 && last.minY >= viewport.minY,"A19 last row scrolls above 16pt bottom inset")
            check(f["details:fade"] == nil,"A19 fade disappears at scroll end")
            let gap = f["details:toggle"]!.minX-f["details:mute"]!.maxX
            check(abs(gap-(width == 720 ? 6 : 12))<0.5,"A19 mute and toggle spacing")
            evidence.append("details \(Int(width)): 3 actual exits and baseline aligned, bottom \(last.maxY), viewport \(viewport.maxY), mute gap \(gap), fade24 before scroll only")
            fixture.navigate(.members(fixture.watches[0].id))
            let edit = frames(Dashboard(model:fixture),size:CGSize(width:width,height:640),scrollTo:"members-bottom-"+fixture.watches[0].linkToken)
            let names = ["chat.example","Terminal","files.example","extra-one.example","extra-two.example"].compactMap { edit["member:"+$0] }
            check(names.count == 5 && names.allSatisfy { abs($0.minX-names[0].minX)<0.5 },"A19 all member names aligned")
            let bottom = edit["memberRow:extra-two.example"]!
            check(bottom.maxY <= 624.5 && bottom.minY >= edit["members:viewport"]!.minY,"A19 fifth member visible with bottom inset")
            evidence.append("members \(Int(width)): text x \(names[0].minX), max error <0.5pt")
        }
        try evidence.joined(separator:"\n").write(to:URL(fileURLWithPath:".build/acceptance/列对齐断言.txt"),atomically:true,encoding:.utf8)
        print("PASS A19 actual coordinates default2exits3members fit, overflow3exits5members fade24/end16, 1140/720 columns and member icons")
    }
}
