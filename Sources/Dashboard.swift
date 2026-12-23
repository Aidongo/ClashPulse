import SwiftUI
import AppKit

@MainActor final class DashboardWindow: NSWindow {
    convenience init(model: Monitor) {
        let rect = NSRect(x:0,y:0,width:1140,height:740)
        self.init(contentRect:rect,styleMask:[.titled,.closable,.resizable,.miniaturizable,.fullSizeContentView],
                  backing:.buffered,defer:false)
        // As the direct content view NSHostingView writes its own sizing
        // preferences back to the window, including a zero minimum for [].
        let container = NSView(frame:rect)
        let host = DashboardHost(rootView:Dashboard(model:model))
        host.sizingOptions = []
        host.frame = container.bounds
        host.autoresizingMask = [.width,.height]
        container.addSubview(host)
        contentView = container
        contentMinSize = Layout.minimum
    }

    // AppKit applies contentMinSize during live resizing but allows smaller
    // frames through setFrame and setContentSize.
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var frame = frameRect
        frame.size.width = max(frame.width,Layout.minimum.width)
        frame.size.height = max(frame.height,Layout.minimum.height)
        super.setFrame(frame,display:flag)
    }
}

struct Dashboard: View {
    @ObservedObject var model: Monitor
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { geo in
            let l = Layout(width:geo.size.width,height:geo.size.height)
            ZStack(alignment:.topLeading) {
                Ink.bg.onTapGesture { model.focus = nil }
                if model.details { Details(model:model) }
                else {
                    overview(l)
                    Lower(model:model,layout:l).frame(width:l.width,height:l.height-l.split).offset(y:l.split)
                }
                Button { model.toggleDetails() } label: {
                    Image(systemName:model.details ? "xmark" : "list.bullet")
                        .font(.system(size:16)).foregroundColor(Ink.sub).frame(width:32,height:32).contentShape(Rectangle())
                }
                .accessibilityLabel(model.details ? "返回看板" : "连接明细")
                .help(model.details ? "返回看板 (Esc)" : "连接明细")
                .position(x:l.width-41,y:26)
                if let watch = model.editing {
                    Color.black.opacity(0.35).contentShape(Rectangle()).onTapGesture { model.editing = nil }
                    GroupEditor(model:model,watch:watch,maxHeight:l.height-64)
                        .position(x:min(l.width-196,max(196,l.width*0.333)),y:l.height/2)
                }
                if model.adding {
                    Color.clear.contentShape(Rectangle()).onTapGesture { model.adding = false }
                    AddWatch(model:model).offset(x:l.addOrigin.x,y:l.addOrigin.y)
                }
            }
            .frame(width:l.width,height:l.height,alignment:.topLeading)
            .animation(Motion.transition(reduced:reduce),value:model.focus)
        }
        .clipped()
        .buttonStyle(.plain).preferredColorScheme(.dark).tint(Ink.purple)
        .onExitCommand { model.escape() }
        .ignoresSafeArea()
    }

    private func overview(_ l: Layout) -> some View {
        let t = model.traffic
        let point = model.selectedPoint
        let focus = model.focus
        let expected: String? = { if case .node(let n) = model.detailWatch?.expected { return n }; return nil }()
        let groups = t.groups(including:expected ?? model.inactiveRoute?.node,frozen:model.frozen,slots:l.slots)
        let gap = l.gap(groups.count)
        let rowWidth = l.rowWidth(groups.count)
        let titleWidth = l.span-rowWidth-20
        return ZStack(alignment:.topLeading) {
            Chart(layout:l,traffic:t,focus:focus ?? model.preview,selectedTime:model.timeCursor)
                .onTapGesture { model.focus = nil; model.resetInspection() }
            if t.online {
                HStack(spacing:7) {
                    Circle().fill(.white).frame(width:7,height:7)
                    Text(model.timeLabel).face(12)
                }.frame(height:16).offset(x:33,y:56)
                let count = model.testing.count
                Button { model.testDelays() } label: {
                    HStack(spacing:6) {
                        if count > 0 { Text("\(model.batchSize-count)/\(model.batchSize)").face(12) }
                        Image(systemName:"bolt").font(.system(size:16)).foregroundColor(Ink.sub)
                    }.frame(minWidth:28,minHeight:28).contentShape(Rectangle())
                }.accessibilityLabel("测速").help(count > 0 ? "测速中" : "测速")
                    .disabled(count > 0 || t.activeNodes.isEmpty)
                    .frame(width:110,alignment:.trailing).offset(x:l.width-171,y:12)
            }
            headline(t,speed:point?.value(focus) ?? Pair(),compact:titleWidth < 300)
                .frame(width:titleWidth,height:60,alignment:.leading)
                .offset(x:32,y:72)
            if focus == nil {
                Today(day:model.day,compact:l.width < 900).offset(x:32,y:140)
            }
            HStack(alignment:.top,spacing:gap) {
                ForEach(groups) { group in node(group,point:point,countWidth:l.countWidth(groups.count)) }
            }.frame(width:rowWidth,alignment:.trailing).offset(x:l.width-32-rowWidth,y:66)
        }.frame(width:l.width,height:l.split)
    }

    @ViewBuilder func headline(_ t: Traffic,speed: Pair,compact: Bool) -> some View {
        if !t.online {
            HStack(spacing:compact ? 8 : 20) {
                Text("未连接").face(38,.semibold,Ink.main)
                Button("打开 Clash Verge") {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"io.github.clash-verge-rev.clash-verge-rev") {
                        NSWorkspace.shared.openApplication(at:url,configuration:.init())
                    }
                }.face(13,.medium,Ink.main).padding(.horizontal,compact ? 8 : 13).frame(height:30)
                    .background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
            }
        } else {
            HStack(spacing:compact ? 8 : 13) {
                if model.detailWatch?.isGroup == true { GroupGlyph().foregroundStyle(Ink.sub).frame(width:26,height:26) }
                if let app = model.focus?.app {
                    AppIcon(name:t.displayName(app),path:t.icons[app],size:32)
                }
                HStack(alignment:.firstTextBaseline,spacing:compact ? 10 : 26) {
                    Speed(down:speed.down).fixedSize().layoutPriority(1)
                    if let key = model.focus {
                        let text = ruleText(key,rows:t.rows.filter { key.matches($0.connection) })
                        Text(text).face(15).truncationMode(.tail).help(text)
                    } else {
                        Label(volume(speed.up,speed:true),systemImage:"arrow.up").face(15)
                            .minimumScaleFactor(0.8)
                            .accessibilityLabel("上传 "+volume(speed.up,speed:true))
                    }
                }
            }.animation(Motion.transition(reduced:reduce || model.timeCursor != nil),value:speed.down)
                .onTapGesture { model.focus = nil; model.resetInspection() }
        }
    }

    private func ruleText(_ key: Focus,rows: [Line]) -> String {
        var seen = Set<String>()
        var names = rows.sorted(by:{ $0.speed.down > $1.speed.down })
            .map(\.connection.matched).filter { seen.insert($0).inserted }
        if names.isEmpty, case .item(.host(let host)) = key,
           let rule = model.evidence.hosts[host]?.route?.rule { names = [rule] }
        return "规则 "+(names.isEmpty ? "—" : names.joined(separator:"、"))
    }

    func node(_ group: NodeGroup,point: Point?,countWidth: Double) -> some View {
        let name = group.names[0], blocked = name == "REJECT"
        let online = model.traffic.online
        let focus = model.focus
        let data = point?.share(group,focus:focus) ?? Share()
        let active = focus == nil || data.count > 0 || model.inactiveRoute?.node == name || focus == group.focus
        let dim = !online || !active || (model.preview != nil && model.preview != group.focus)
        let title = blocked ? "拦截" : group.name
        let rejected = (point != nil ? point?.rejected : model.traffic.rejected).map { "\($0) 次" } ?? ""
        let speed = volume(data.down,speed:true)
        let latency = model.timeCursor == nil ? model.delayText(group) : ""
        let wrong = model.detailWatch.flatMap { model.routing.results[$0.id] }?.wrong.first { group.names.contains($0.node) }
        let help = group.names.map { node in
            let value = focus == nil ? (model.timeCursor == nil ? model.delayText(node) : "") : model.exit(host:nil,node:node).help
            return node+" "+value
        }.joined(separator:"\n")
        return Button { if !blocked { model.select(group.focus) } } label: {
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:8) {
                    Flag(code:group.other ? "" : model.evidence.region(name),size:16)
                    Text(title).face(13.5,.semibold,Ink.main).help(title)
                    if let watch = model.detailWatch {
                        if wrong != nil { Text("走错").face(10,.medium,Ink.amber).measureColumn("node:"+name+":wrong") }
                        else if case .node(let expected) = watch.expected, group.names.contains(expected) { Text("应走").face(10).measureColumn("node:"+name+":expected") }
                    }
                }.frame(height:20)
                if online && active {
                    HStack(spacing:4) {
                        if blocked {
                            Text(rejected).face(13,.regular,Ink.main)
                        } else if let focus {
                            let rows = model.traffic.rows.filter { focus.matches($0.connection) && group.focus.matches($0.connection) }
                            let result = group.other && wrong != nil
                                ? FocusExit([wrong!.location.map(Exit.measured) ?? (wrong!.node == direct ? .local : .unknown("出口尚未实测"))],grouped:true)
                                : model.focusExit(rows,grouped:group.other)
                            if !result.region.isEmpty { Flag(code:result.region,size:16).measureColumn("node:"+name+":region:"+result.region) }
                            Text(result.label).face(13,.regular,Ink.main)
                                .minimumScaleFactor(group.other ? 0.62 : 0.85).help(result.help).measureColumn("node:"+name+":address:"+result.label)
                            Spacer(minLength:0)
                            Text("\(data.count) 条").face(13,.regular,Ink.weak).fixedSize().measureColumn("node:"+name+":count")
                        } else {
                            Text(speed).face(13,.regular,Ink.main).minimumScaleFactor(0.85)
                            Spacer(minLength:0)
                            Text(latency).face(13,.regular,Ink.weak).minimumScaleFactor(0.8)
                        }
                    }.frame(height:18).padding(.top,6)
                    if !blocked {
                        Portion(fraction:data.fraction(of:point?.value(focus).down ?? 0),
                                color:wrong != nil ? Ink.amber : name == direct ? Ink.bar : Ink.purple)
                            .frame(height:3).padding(.top,8).measureColumn("node:"+name+":bar")
                    }
                }
            }.frame(width:blocked ? countWidth : 126,height:55,alignment:.topLeading).contentShape(Rectangle()).measureColumn("node:"+name+":column")
        }.help(help).accessibilityLabel(title)
            .accessibilityValue(blocked ? rejected : speed+" "+latency)
            .allowsHitTesting(online && !blocked)
            .opacity(dim ? 0.3 : 1)
            .animation(Motion.transition(reduced:reduce),value:dim)

    }
}

struct Lower: View {
    @ObservedObject var model: Monitor
    let layout: Layout
    var body: some View {
        let top = Array(model.traffic.apps.sorted { $0.value.total > $1.value.total }.prefix(5))
        HStack(spacing:0) {
            VStack(spacing:0) {
                HStack {
                    Text("关注")
                    if model.saveFailed { Text("未能保存数据") }
                    Spacer()
                    Button { model.showAdd() } label: {
                        Image(systemName:"plus").font(.system(size:14)).foregroundColor(Ink.sub).frame(width:20,height:20)
                    }.help("添加关注").accessibilityLabel("添加关注")
                }.face(12,.regular,Ink.weak).padding(.horizontal,12).frame(height:20).padding(.bottom,8)
                if model.watches.isEmpty {
                    Button("添加域名或应用") { model.showAdd() }.face(14)
                        .padding(.leading,12).frame(maxWidth:.infinity,alignment:.leading).frame(height:34)
                } else {
                    ScrollView {
                        VStack(spacing:0) {
                            ForEach(model.watches) { watch in watchRow(watch) }
                        }
                    }.scrollIndicators(.never).padding(.bottom,16)
                }
                Spacer(minLength:0)
            }.padding(.horizontal,20).padding(.top,16).frame(width:(layout.width-1)/2)
            Rectangle().fill(Ink.line).frame(width:1)
            Group {
                if let watch = model.detailWatch { GroupDetails(model:model,watch:watch) }
                else { VStack(alignment:.leading,spacing:0) {
                Text("应用").face(12,.regular,Ink.weak).padding(.leading,12).frame(height:20).padding(.bottom,8)
                ForEach(top,id:\.key) { app,usage in
                    let key = Focus.item(.app(app))
                    let path = model.traffic.icons[app]
                    let title = model.traffic.displayName(app)
                    Button { model.select(key) } label: {
                        HStack(spacing:12) {
                            AppIcon(name:title,path:path).padding(.horizontal,2)
                            Text(title).face(14,.semibold,Ink.main).frame(width:layout.appNameWidth,alignment:.leading).help(title)
                            GeometryReader { g in
                                let scale = Double(g.size.width)/max(1,top.first?.value.total ?? 1)
                                HStack(spacing:2) {
                                    if usage.proxy > 0 {
                                        Capsule().fill(Ink.purple).frame(width:max(0,usage.proxy*scale-(usage.local > 0 ? 2 : 0)))
                                    }
                                    if usage.local > 0 { Capsule().fill(Ink.bar).frame(width:usage.local*scale) }
                                }
                            }.frame(height:4)
                            Text(volume(usage.total)).face().minimumScaleFactor(0.85).frame(width:62,alignment:.trailing)
                        }.padding(.horizontal,12).frame(height:34).contentShape(Rectangle())
                    }.help(title).accessibilityLabel(title+" "+volume(usage.total)).modifier(Highlight(model:model,key:key))
                }
                Spacer(minLength:0)
            }.padding(.horizontal,20).padding(.top,16) }
            }.frame(width:(layout.width-1)/2,alignment:.leading)
        }.overlay(alignment:.top) { Rectangle().fill(Ink.line).frame(height:1) }
            .contentShape(Rectangle()).onTapGesture { model.focus = nil }
    }
    func watchRow(_ watch: Watch) -> some View {
        let id = watch.id
        let title = watch.isGroup ? watch.title : model.traffic.title(id)
        let results = model.exits(id).map(\.1)
        return Button { model.select(.item(id),acknowledge:true) } label: {
            HStack(spacing:10) {
                if watch.isGroup { GroupGlyph().foregroundStyle(Ink.sub).frame(width:18,height:18).measureColumn("groupGlyph").frame(width:22,height:22) }
                else if id.host != nil { Flag(code:"").frame(width:22).help(title) }
                else { AppIcon(name:title,path:model.traffic.icons[id.name]) }
                Text(title).face(14,.semibold,Ink.main).frame(maxWidth:.infinity,alignment:.leading).help(title)
                if watch.expected != nil, let result = model.routing.results[id] {
                    RouteBadge(watch:watch,result:result,compact:layout.width < 900).frame(maxWidth:layout.width < 900 ? 216 : 300,alignment:.trailing).layoutPriority(1).opacity(result.dim ? 0.48 : 1)
                } else {
                    ExitLabel(results:results,previous:watch.change,columnKey:watch.linkToken).fixedSize(horizontal:true,vertical:false)
                        .opacity(model.nodes(id).isEmpty && !results.contains(.pending) ? 0.48 : 1)
                }
            }.padding(.horizontal,12).frame(height:34).contentShape(Rectangle())
        }.modifier(Highlight(model:model,key:.item(id))).contextMenu {
            Button("编辑") { model.edit(watch) }
            Button("重新检测") { model.recheck(id) }
            Button("取消关注") { model.remove(id) }
        }
    }
}

struct Highlight: ViewModifier {
    @ObservedObject var model: Monitor
    let key: Focus
    func body(content: Content) -> some View {
        content.background(model.focus == key ? .white.opacity(0.06) : .clear,in:RoundedRectangle(cornerRadius:7))
            .opacity(model.traffic.online && (model.focus == nil || model.focus == key) ? 1 : 0.3)
    }
}

struct ExitLabel: View {
    let results: [Exit]
    var previous: Location?
    var aligned = true
    var columnKey = ""
    private let amber = Color(hex:0xE3B557)
    var body: some View {
        let known = results.filter { $0.location != nil || $0 == .local }
        let current = known.first?.location
        let multi = results.count > 1 && !known.isEmpty
        let missing = results.contains(.pending) ? "检测中…" : results.first?.label ?? "—"
        let label = multi ? "\(results.count) 个出口" : known.first?.label ?? missing
        let help = results.map(\.help).joined(separator:"\n") +
            (previous.map { "\n上次 "+($0.region == direct ? "直连" : Region.name($0.region)+" "+$0.ip) } ?? "")
        HStack(spacing:7) {
            if let previous, !known.isEmpty {
                if !previous.region.isEmpty, let next = known.first == .local ? direct : current?.region,
                   !next.isEmpty, previous.region != next {
                    Flag(code:previous.region,size:16)
                    Image(systemName:"arrow.right").face(13,.medium,amber)
                } else { Text("IP 已更换").face(13,.medium,amber) }
            }
            HStack(spacing:-5) {
                ForEach(Array(results.prefix(3).enumerated()),id:\.offset) { _,exit in
                    if exit == .local { Flag(code:direct,size:16) }
                    else if let code = exit.location?.region.nonempty {
                        Flag(code:code,size:16).background(Circle().fill(Ink.bg).padding(-1))
                    } else if multi && exit.location == nil {
                        Image(systemName:"questionmark.circle.fill").face(16).background(Ink.bg,in:Circle())
                    }
                }
            }
            .frame(width:aligned ? 32 : nil,alignment:.trailing).measureColumn(columnKey+":flag")
            let color = (previous != nil && !known.isEmpty) || !aligned ? Ink.main : Ink.sub
            if aligned {
                AddressText(text:label,color:color).measureColumn(columnKey+":ip")
            } else { Text(label).face(13,.regular,color) }
        }.help(help).accessibilityElement(children:.combine).accessibilityHint(help)
    }
}

// Handle the graph and header in one coordinate space so adjacent columns
// can hand off the preview without briefly releasing the frozen ranking.
@MainActor final class DashboardHost: NSHostingView<Dashboard> {
    private var tracking: NSTrackingArea?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseMoved,.mouseEnteredAndExited],
                                  owner:self,userInfo:nil)
        addTrackingArea(area)
        tracking = area
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with:event)
        let model = rootView.model
        guard !model.details, !model.adding, model.editing == nil, model.traffic.online else { return }
        let xy = convert(event.locationInWindow,from:nil)
        let l = Layout(width:bounds.width,height:bounds.height)
        let x = Double(xy.x), y = Double(isFlipped ? xy.y : bounds.height-xy.y)
        if x >= 32 && x <= l.right+4 && y >= l.top-36 && y <= l.base {
            let time = model.traffic.now-(l.right-x)*300/l.span
            let nearest = Chart.nearest(time:time,in:model.traffic.history.points)
            if nearest == nil && model.preview != nil { model.resetInspection() }
            else { model.inspect(nearest) }
            return
        }
        if model.focus == nil, (66...121).contains(y) {
            let groups = model.traffic.groups(including:nil,frozen:model.frozen,slots:l.slots)
            let stride = l.gap(groups.count)+126
            for (i,g) in groups.enumerated() where g.names.first != "REJECT" {
                let edge = l.right-l.rowWidth(groups.count)+Double(i)*stride+126
                if x >= edge-126 && x <= edge {
                    if model.preview != g.focus { model.previewNode(g.focus,entering:true) }
                    return
                }
            }
        }
        if model.timeCursor != nil || model.preview != nil { model.resetInspection() }
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with:event)
        if event.trackingArea === tracking { rootView.model.resetInspection() }
    }
}
