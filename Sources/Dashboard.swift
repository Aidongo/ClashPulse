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
                Ink.bg.onTapGesture { model.navigate(.apps) }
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

            }
            .frame(width:l.width,height:l.height,alignment:.topLeading)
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
        let groups = model.headerGroups(l)
        let names = ExitName.labels(groups.filter { !$0.other }.map { model.displayExit($0.names[0]) })
        let gap = l.gap(groups.count)
        let rowWidth = l.rowWidth(groups.count)
        let titleWidth = l.span-rowWidth-20
        return ZStack(alignment:.topLeading) {
            Chart(layout:l,traffic:t,focus:focus ?? model.preview,selectedTime:model.timeCursor)
                .onTapGesture { model.navigate(.apps); model.resetInspection() }
            if t.online {
                if model.timeCursor != nil { Text(model.timeLabel).face(12).offset(x:32,y:32) }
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
            let speed = point?.value(focus) ?? Pair()
            let compact = l.compact || titleWidth < 310
            VStack(alignment:.leading,spacing:6) {
                headline(t,speed:speed,compact:compact)
                    .frame(height:58,alignment:.leading)
                HStack(spacing:12) {
                    if focus == nil { Today(day:model.day,compact:compact) }
                    if compact && t.online { upload(speed,compact:true) }
                }
            }.frame(width:titleWidth,alignment:.leading).offset(x:32,y:52)
            HStack(alignment:.top,spacing:gap) {
                ForEach(groups) { group in node(group,point:point,countWidth:l.blocked,names:names) }
            }.frame(width:rowWidth,alignment:.trailing).offset(x:l.width-32-rowWidth,y:58)
        }.frame(width:l.width,height:l.split)
    }

    private func upload(_ speed:Pair,compact:Bool) -> some View {
        let up = speed.up == 0 ? "0 B/s" : volume(speed.up,speed:true)
        return Text("↑ "+up).face(compact ? 12 : 15).minimumScaleFactor(compact ? 0.92 : 0.75).accessibilityLabel("上传 "+up)
    }
    @ViewBuilder func headline(_ t: Traffic,speed: Pair,compact: Bool) -> some View {
        if !t.online {
            HStack(spacing:compact ? 8 : 20) {
                Text("未连接").face(compact ? 24 : 38,.semibold,Ink.main)
                Button("打开 Clash Verge") {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"io.github.clash-verge-rev.clash-verge-rev") {
                        NSWorkspace.shared.openApplication(at:url,configuration:.init())
                    }
                }.face(13,.medium,Ink.main).padding(.horizontal,compact ? 8 : 13).frame(height:30)
                    .background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
            }
        } else {
            HStack(spacing:compact ? 8 : 13) {
                if let watch = model.detailWatch { SubjectIcon(model:model,id:watch.id,group:watch.isGroup,size:34) }
                else if let app = model.focus?.app { AppIcon(name:app,path:t.icons[app],size:34) }
                HStack(alignment:.firstTextBaseline,spacing:22) {
                    Speed(down:speed.down,size:compact ? 38 : 48).fixedSize().layoutPriority(1)
                    if !compact { upload(speed,compact:false) }
                }
            }.animation(Motion.transition(reduced:reduce || model.timeCursor != nil),value:speed.down)
                .onTapGesture { model.navigate(.apps); model.resetInspection() }
        }
    }

    func node(_ group:NodeGroup,point:Point?,countWidth:Double,names:[String:String]) -> some View {
        let name = group.names[0], blocked = name == "REJECT"
        let focus = model.focus
        let data = point?.share(group,focus:focus) ?? Share()
        let result = model.detailWatch.flatMap { model.routing.results[$0.id] }
        let wrong = result?.highlighted.first { group.names.contains($0.node) }
        let active = focus == nil || data.count > 0 || focus == group.focus || wrong != nil
        let dim = !model.traffic.online || !active || (model.preview != nil && model.preview != group.focus)
        let title = blocked ? "拦截" : group.other ? group.name : names[name] ?? group.name
        let rejected = (point?.rejected ?? model.traffic.rejected).map(String.init) ?? "—"
        let speed = data.down == 0 ? "0 B/s" : volume(data.down,speed:true)
        let latency = model.timeCursor == nil ? model.delayText(group) : ""
        let location = wrong?.location ?? result?.actual.first(where:{$0.node == name})?.location ?? model.displayExit(name).location
        let address = group.other ? wrong?.location?.ip ?? "" : name == direct ? "" : location?.ip ?? "不确定"
        let code = group.other ? wrong?.region ?? "" : location?.region ?? model.evidence.region(name)
        let help = blocked ? "明细从打开看板开始记录" : group.names.map { $0+" "+model.exit(host:nil,node:$0).help }.joined(separator:"\n")+" "+address
        return Button {
            if blocked { model.toggleDetails(.blocked) } else { model.select(group.focus) }
        } label: {
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:7) {
                    if blocked {
                        Image(systemName:"nosign").face(14,.semibold)
                        if countWidth > 40 {
                            Text(title).face(14,.semibold,Ink.main)
                            Image(systemName:"chevron.right").face(10)
                        }
                    } else {
                        Flag(code:code,size:17).measureColumn("node:"+name+":region:"+code)
                        Text(title).face(14,.semibold,wrong == nil ? Ink.main : Ink.alert).minimumScaleFactor(11.0/14)
                            .measureColumn("node:"+name+":name")
                        Spacer(minLength:0)
                        Text(speed).face(13,.regular,Ink.main).fixedSize().measureColumn("node:"+name+":speed")
                    }
                }.frame(height:20)
                HStack(spacing:3) {
                    Text(blocked ? rejected : address).face().truncationMode(.middle).minimumScaleFactor(11.0/13)
                        .measureColumn("node:"+name+":address:"+(blocked ? rejected : address))
                    if !blocked {
                        Spacer(minLength:0)
                        Text(latency).face(12,.regular,Ink.weak).minimumScaleFactor(11.0/12)
                    }
                }.frame(height:18).padding(.top,4)
                if !blocked {
                    Portion(fraction:data.fraction(of:point?.value(focus).down ?? 0),
                            color:wrong != nil ? Ink.alert : name == direct ? Ink.bar : Ink.purple)
                        .frame(height:3).padding(.top,8).measureColumn("node:"+name+":bar")
                }
            }.frame(width:blocked ? countWidth : 164,height:55,alignment:.topLeading)
                .opacity(dim ? 0.3 : 1)
                .animation(Motion.transition(reduced:reduce),value:dim)
                .contentShape(Rectangle()).measureColumn("node:"+name+":column")
        }.help(help).accessibilityLabel(title)
            .accessibilityValue(blocked ? rejected : address+" "+speed+" "+latency)
            .disabled(!blocked && !model.traffic.online)
    }
}

private struct WatchReveal: ViewModifier {
    let height: CGFloat
    func body(content: Content) -> some View { content.frame(height:height,alignment:.top).clipped() }
}

struct Lower: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @ObservedObject var model: Monitor
    let layout: Layout
    var body: some View {
        HStack(spacing:0) {
            VStack(spacing:0) {
                HStack {
                    Text("关注")
                    if model.saveFailed { Text("未能保存数据") }
                    Spacer()
                    Button { model.showAdd() } label: {
                        ZStack {
                            Image(systemName:reduce && model.page == .add ? "xmark" : "plus")
                                .rotationEffect(.degrees(!reduce && model.page == .add ? 45 : 0))
                                .contentTransition(.opacity)
                        }.animation(.easeInOut(duration:0.32),value:model.page == .add)
                            .font(.system(size:14)).foregroundColor(Ink.sub).frame(width:20,height:20)
                    }.help(model.page == .add ? "关闭添加" : "添加关注").accessibilityLabel(model.page == .add ? "关闭添加" : "添加关注").measureColumn("action:add")
                }.face(12,.regular,Ink.weak).padding(.horizontal,12).frame(height:20).padding(.bottom,8)
                if model.watches.isEmpty && model.removal == nil {
                    Button("添加关注") { model.showAdd() }.face(14)
                        .padding(.leading,12).frame(maxWidth:.infinity,alignment:.leading).frame(height:36)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing:0) {
                                ForEach(Array(model.watches.enumerated()),id:\.element.id) { index,watch in
                                    if let removed = model.removal, removed.index == index { undoRow(removed) }
                                    watchRow(watch).measureColumn("watch:"+watch.linkToken).id(watch.id)
                                        .transition(reduce ? .opacity : .asymmetric(
                                            insertion:.modifier(active:WatchReveal(height:0),identity:WatchReveal(height:36)).combined(with:.opacity),
                                            removal:.opacity))
                                }
                                if let removed = model.removal, removed.index >= model.watches.count { undoRow(removed) }
                            }
                        }.scrollIndicators(.never).padding(.bottom,16)
                            .onChange(of:model.page.target) {
                                if let id = model.page.target { proxy.scrollTo(id) }
                            }
                    }
                }
                Spacer(minLength:0)
            }.animation(reduce ? .easeOut(duration:0.24) : .spring(duration:0.42,bounce:0.13),value:model.watches.map(\.id))
                .padding(.horizontal,20).padding(.top,16).frame(width:(layout.width-1)/2)
            Rectangle().fill(Ink.line).frame(width:1)
            WatchPane(model:model).frame(width:(layout.width-1)/2,alignment:.leading)

        }.background(Ink.bg.onTapGesture { model.navigate(.apps) })
            .overlay(alignment:.top) { Rectangle().fill(Ink.line).frame(height:1) }

    }
    private func undoRow(_ removed: RemovedWatch) -> some View {
        HStack(spacing:8) {
            Text("已移除 "+removed.watch.title).face(12).truncationMode(.tail)
            Spacer(minLength:0)
            Button("撤销") { model.undoRemoval() }.face(12,.medium,Ink.purple)
        }.padding(.horizontal,12).frame(height:36).accessibilityElement(children:.contain)
    }
    func watchRow(_ watch: Watch) -> some View {
        let id = watch.id
        let title = watch.isGroup ? watch.title : model.traffic.title(id)
        let results = model.exits(id).map(\.1)
        return Button { model.select(.item(id),acknowledge:true) } label: {
            HStack(spacing:10) {
                SubjectIcon(model:model,id:id,group:watch.isGroup).frame(width:22)
                Text(title).face(14,.semibold,Ink.main).frame(minWidth:60,maxWidth:.infinity,alignment:.leading)
                    .measureColumn(watch.linkToken+":name").help(title)
                if watch.expected != nil, let result = model.routing.results[id] {
                    RouteBadge(watch:watch,result:result,compact:layout.width < 900)
                        .layoutPriority(1).opacity(result.dim ? 0.48 : 1)
                } else {
                    ExitLabel(results:results,previous:watch.change,columnKey:watch.linkToken).layoutPriority(1)
                        .opacity(model.nodes(id).isEmpty && !results.contains(.pending) ? 0.48 : 1)
                }
            }.padding(.horizontal,12).frame(height:36).contentShape(Rectangle())
        }.modifier(Highlight(model:model,key:.item(id),watchRow:true)).contextMenu {
            Button("重新检测") { model.recheck(id) }
            Button("取消关注") { model.remove(id) }
        }
    }
}

struct Highlight: ViewModifier {
    @ObservedObject var model: Monitor
    let key: Focus
    var watchRow = false
    func body(content: Content) -> some View {
        let keepVisible = watchRow && model.page.target != nil
        let wrong = watchRow && model.watches.contains { key == .item($0.id) && model.routing.results[$0.id]?.alert == true }
        return content.background(wrong ? Ink.warningRow : model.focus == key ? .white.opacity(0.06) : .clear,in:RoundedRectangle(cornerRadius:7))
            .opacity(model.traffic.online && (wrong || keepVisible || model.focus == nil || model.focus == key) ? 1 : 0.3)
    }
}

struct ExitLabel: View {
    let results: [Exit]
    var previous: Location?
    var aligned = true
    var columnKey = ""
    var body: some View {
        let known = results.filter { $0.location != nil || $0 == .local }
        let current = known.first?.location
        let multi = results.count > 1 && !known.isEmpty
        let codes: [String?] = results.prefix(3).reduce(into:[]) { codes,exit in
            if exit == .local { codes.append(direct) }
            else if let code = exit.location?.region.nonempty { codes.append(code) }
            else if multi && exit.location == nil { codes.append(nil) }
        }
        let missing = results.contains(.pending) ? "检测中…" : results.first?.label ?? "—"
        let label = multi ? "\(results.count) 个出口" : known.first?.label ?? missing
        let help = results.map(\.help).joined(separator:"\n") +
            (previous.map { "\n上次 "+($0.region == direct ? "直连" : Region.name($0.region)+" "+$0.ip) } ?? "")
        HStack(spacing:7) {
            if let previous, !known.isEmpty {
                if !previous.region.isEmpty, let next = known.first == .local ? direct : current?.region,
                   !next.isEmpty, previous.region != next {
                    Flag(code:previous.region,size:16)
                    Image(systemName:"arrow.right").face(13,.medium,Ink.sub)
                } else { Text("IP 已更换").face(13,.medium,Ink.sub).minimumScaleFactor(0.7) }
            }
            ExitIcons(codes:codes,overlap:5,columnKey:columnKey,outlined:true)
                .frame(minWidth:aligned ? 16 : nil,alignment:.trailing).measureColumn(columnKey+":flag")
            let color = aligned ? Ink.sub : Ink.main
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
        guard !model.details, !model.page.isSearch, model.traffic.online else { return }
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
        if model.focus == nil, (58...113).contains(y) {
            let groups = model.headerGroups(l)
            let stride = l.gap(groups.count)+l.column
            for (i,g) in groups.enumerated() where g.names.first != "REJECT" {
                let edge = l.right-l.rowWidth(groups.count)+Double(i)*stride+l.column
                if x >= edge-l.column && x <= edge {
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

extension Traffic {
    func headerGroups(frozen:[String]?,slots:Int,priority:[String] = []) -> [NodeGroup] {
        let order = frozen ?? self.order
        if order.count <= slots { return groups(including:nil,frozen:frozen,slots:slots) }
        // Keep the normal ranking intact unless a column must be collapsed.
        let all = order+[direct]
        let ranked = priority + all.filter { !priority.contains($0) }
        let visible = ranked.prefix(slots)
        let others = all.filter { !visible.contains($0) }
        return visible.map { NodeGroup(names:[$0]) } +
            [NodeGroup(names:others,other:true),NodeGroup(names:["REJECT"])]
    }
}
extension Monitor {
    func headerGroups(_ layout:Layout) -> [NodeGroup] {
        var keys = frozen ?? traffic.order
        var priority = [String]()
        for watch in watches {
            guard let result = routing.results[watch.id],result.alert else { continue }
            for exit in result.highlighted where !priority.contains(exit.node) {
                priority.append(exit.node)
                if exit.node != direct && !keys.contains(exit.node) { keys.append(exit.node) }
            }
        }
        return traffic.headerGroups(frozen:keys,slots:layout.slots,priority:priority)
    }
    func displayExit(_ node:String) -> ActualExit {
        let location = evidence.resolve(nil,node:node).location ?? watches.lazy.compactMap { $0.recorded(node) }.first
        return ActualExit(node:node,location:location)
    }
}
