import SwiftUI
import AppKit

struct Today: View {
    let day: DayUsage
    var compact = false
    var body: some View {
        let time = day.first.formatted(.dateTime.hour(.twoDigits(amPM:.omitted)).minute(.twoDigits))
        HStack(spacing:compact ? 8 : 13) {
            Text(day.complete ? "今天" : time+" 起").foregroundStyle(Ink.sub)
            Text(volume(day.total)).fontWeight(.semibold).foregroundStyle(Ink.main)
        }.font(.system(size:compact ? 12 : 13)).monospacedDigit().lineLimit(1)
            .help("下载 "+volume(day.download)+" 上传 "+volume(day.upload)+"。只统计经过 Clash 的流量，包括直连。不等于机场套餐用量。")
            .accessibilityLabel("今日流量 "+volume(day.total)+" 下载 "+volume(day.download)+" 上传 "+volume(day.upload))
    }
}

struct RouteBadge: View {
    let watch: Watch
    let result: RouteResult
    var compact = false
    var body: some View {
        let actual = result.highlighted.first ?? result.actual.first
        HStack(spacing:7) {
            if result.status == .missing { Text("已失效").face(13,.medium,Ink.alert) }
            else {
                if result.alert {
                    Flag(code:watch.baselineRegion,size:16).opacity(0.38)
                    Image(systemName:"chevron.right").face(11,.semibold,Ink.alert)
                } else if result.status == .ipChanged { Text("IP 已更换").face(11) }
                Flag(code:actual?.region ?? "",size:17).measureColumn(watch.linkToken+":icon:0").measureColumn(watch.linkToken+":flag")
                AddressText(text:actual.map { $0.node == direct ? "直连" : $0.location?.ip ?? "不确定" } ?? "—",color:result.alert ? Ink.alert : Ink.sub).measureColumn(watch.linkToken+":ip")
            }
        }.help(result.actual.map { $0.node+" "+($0.location?.ip ?? "不确定") }.joined(separator:"\n"))
    }
}

// One mounted page per navigation destination. Data updates never change its
// identity, so AppKit editors and the scroll view retain their local state.
struct WatchPane: View {
    @ObservedObject var model: Monitor
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { geometry in
            let page = model.page
            ZStack {
                pane(page,width:geometry.size.width)
                    .frame(width:geometry.size.width,height:geometry.size.height,alignment:.topLeading)
                    .id(page)
                    .transition(.asymmetric(
                        insertion:.offset(x:Motion.offset(direction:model.pageDirection,reduced:reduce)).combined(with:.opacity),
                        removal:.offset(x:Motion.offset(direction:-model.pageDirection,reduced:reduce)).combined(with:.opacity)))
            }.animation(Motion.page(reduced:reduce),value:page)
        }.clipped()
    }
    // The outgoing view must keep rendering its own destination during removal.
    @ViewBuilder private func pane(_ page: WatchPage,width:CGFloat) -> some View {
        switch page {
        case .apps: Applications(model:model,nameWidth:min(104,104*(width*2+1)/960))
        case .add,.baseline,.members: WatchSearch(model:model,page:page)
        default:
            if let id = page.target {
                WatchSettings(model:model,system:model.system,id:id,page:page,compact:width<490)
            }
        }
    }
}

struct Applications: View {
    @ObservedObject var model: Monitor
    let nameWidth: CGFloat
    var body: some View {
        let top = Array(model.traffic.apps.sorted { $0.value.total > $1.value.total }.prefix(5))
        VStack(alignment:.leading,spacing:0) {
            Text("应用").face(12,.regular,Ink.weak).padding(.horizontal,12).frame(height:20).padding(.bottom,8)
            ForEach(top,id:\.key) { app,usage in
                let key = Focus.item(.app(app)), title = model.traffic.displayName(app)
                Button { model.select(key) } label: {
                    HStack(spacing:12) {
                        AppIcon(name:title,path:model.traffic.icons[app],size:20)
                        Text(title).face(14,.semibold,Ink.main).frame(width:nameWidth,alignment:.leading).help(title)
                        GeometryReader { g in
                            let scale = Double(g.size.width)/max(1,top.first?.value.total ?? 1)
                            HStack(spacing:2) {
                                if usage.proxy > 0 { Capsule().fill(Ink.purple).frame(width:max(0,usage.proxy*scale-(usage.local > 0 ? 2 : 0))) }
                                if usage.local > 0 { Capsule().fill(Ink.bar).frame(width:usage.local*scale) }
                            }
                        }.frame(height:4)
                        Text(volume(usage.total)).face().frame(width:62,alignment:.trailing)
                    }.padding(.horizontal,12).frame(height:36).contentShape(Rectangle())
                }.modifier(Highlight(model:model,key:key)).accessibilityLabel(title+" "+volume(usage.total))
            }
            Spacer(minLength:0)
        }.padding(.horizontal,20).padding(.top,16)
    }
}

struct WatchSearch: View {
    @ObservedObject var model: Monitor
    let page: WatchPage
    var body: some View {
        let candidates = model.candidates
        VStack(spacing:0) {
            HStack(spacing:10) {
                if page != .add {
                    Button { model.escape() } label: { Image(systemName:"chevron.left").face(12).frame(width:16,height:28) }.accessibilityLabel("返回")
                } else { Image(systemName:"magnifyingglass").face(14) }
                ZStack(alignment:.leading) {
                    if model.search.isEmpty { Text(model.searchPrompt).face(14,.regular,Ink.weak) }
                    QueryInput(model:model).frame(height:20)
                }
            }.padding(.horizontal,12).frame(height:34).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                .padding(.bottom,2).measureColumn("search:header")
            ScrollViewReader { proxy in
                PaneScroll(key:scrollKey) {
                    LazyVStack(spacing:0) {
                        if let options = model.baselineOptions, let watch = model.pageWatch {
                            ForEach(Array(options.enumerated()),id:\.element.id) { index,item in
                                option(item,index,watch).id(item.id)
                            }
                            if options.isEmpty { empty }
                        } else if case .members = page,model.search.isEmpty,let watch = model.pageWatch {
                            ForEach(watch.members ?? [watch.id],id:\.self) { member in
                                MemberRow(model:model,watch:watch,member:member)
                            }
                        } else {
                            ForEach(Array(candidates.enumerated()),id:\.element.id) { index,item in
                                candidate(item,index).id(item.id)
                            }
                            if candidates.isEmpty { empty }
                        }
                    }.padding(.bottom,16).background(SearchListAnchor(model:model,page:page)).id("members-bottom-"+(model.pageWatch?.linkToken ?? ""))
                }.onChange(of:model.search) { scroll(to:0,proxy:proxy,anchor:.top) }
                    .onChange(of:model.cursor) { scroll(to:model.cursor,proxy:proxy,anchor:nil) }
            }
        }.padding(.horizontal,20).padding(.top,8)
    }
    private func scroll(to index:Int,proxy:ScrollViewProxy,anchor:UnitPoint?) {
        guard model.page == page else { return }
        if let options = model.baselineOptions {
            if options.indices.contains(index) { proxy.scrollTo(options[index].id,anchor:anchor) }
        } else if model.candidateOrder.indices.contains(index) {
            proxy.scrollTo(model.candidateOrder[index],anchor:anchor)
        }
    }
    private var scrollKey:String { if case .members = page { return "members" }; return "search" }
    private var empty:some View {
        Text("没有结果").face().padding(12).help("输入完整域名也可以添加，基准支持 IPv4 或 IPv6")
    }
    private func candidate(_ item:Candidate,_ index:Int) -> some View {
        let preset = item.id == Monitor.gptID
        let title = preset ? "ChatGPT" : model.traffic.title(item.id)
        let hint = preset ? "ChatGPT 和相关域名" : item.node ?? "不确定"
        return Button { model.chooseCandidate(item.id) } label: {
            HStack(spacing:12) {
                SubjectIcon(model:model,id:preset ? .app("ChatGPT") : item.id)
                Text(title).face(14,.semibold,Ink.main)
                Spacer(minLength:0)
                if let node = item.node { Flag(code:model.evidence.region(node),size:17) }
            }.padding(.horizontal,12).frame(height:36).contentShape(Rectangle())
                .background(model.cursor == index ? Ink.line : .clear,in:RoundedRectangle(cornerRadius:7))
        }.measureColumn("candidate:\(index)").onHover { if $0 && model.page == page && model.cursor != index { model.cursor = index } }
            .help(hint).accessibilityLabel(title+"，"+hint+"，"+(page == .add ? "添加关注" : "加入"))
    }
    private func option(_ item:BaselineOption,_ index:Int,_ watch:Watch) -> some View {
        let checked = watch.expected == item.value
        let help = (item.value?.label ?? "")+" "+item.hint
        return Button { model.setBaseline(item.value,for:watch.id) } label: {
            HStack(spacing:10) {
                if item.value == nil { Image(systemName:"xmark").face(12).frame(width:17) }
                else { Flag(code:item.region,size:17) }
                Text(item.name).face(14,.semibold,item.value == nil ? Ink.sub : Ink.main).truncationMode(.middle)
                Spacer(minLength:0)
                Text(item.kind).face(13,.regular,Ink.weak)
                Image(systemName:"checkmark").face(13,.semibold,Ink.purple).opacity(checked ? 1 : 0).frame(width:16)
            }.padding(.horizontal,12).frame(height:36).contentShape(Rectangle())
                .background(model.cursor == index ? Ink.line : .clear,in:RoundedRectangle(cornerRadius:7))
        }.measureColumn(item.value.map { "option:"+$0.label } ?? "action:none")
            .onHover { if $0 && model.page == page && model.cursor != index { model.cursor = index } }
            .help(help).accessibilityLabel(item.name+" "+item.kind+" "+help+(checked ? "，已选中" : ""))
    }
}

struct SubjectIcon: View {
    @ObservedObject var model: Monitor
    let id: Subject
    var group = false
    var size:Double = 20
    var body: some View {
        let app = group ? model.watches.first(where:{$0.id == id})?.iconApp : id.host == nil ? id.name : nil
        Group {
            if let app { AppIcon(name:app,path:model.traffic.icons[app],size:size) }
            else if group { GroupGlyph().foregroundStyle(Ink.sub).frame(width:18,height:18).measureColumn("groupGlyph") }
            else { Flag(code:"",size:18) }
        }.frame(width:size,height:size)
    }
}

private extension Expectation {
    var isIP:Bool { if case .ip = self { return true }; return false }
}

struct WatchSettings: View {
    @ObservedObject var model: Monitor
    @ObservedObject var system: SystemServices
    let id: Subject
    let page: WatchPage
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var name = ""
    @FocusState private var nameFocused: Bool
    private var watch: Watch? { model.watches.first { $0.id == id } }
    var body: some View {
        if let watch {
            VStack(spacing:0) {
                title(watch)
                PaneScroll(key:"details") { item(watch) }
            }.padding(.horizontal,20).padding(.top,16)
                .onAppear { if watch.isGroup { name = watch.title } }
                .onChange(of:nameFocused) { if !nameFocused { saveName(watch) } }
        }
    }
    private func saveName(_ watch: Watch) {
        if model.editingName?.id == id { model.commitName() }
        name = model.watches.first(where:{$0.id == id})?.title ?? watch.title
    }
    private func title(_ watch: Watch) -> some View {
        HStack(spacing:9) {
            SubjectIcon(model:model,id:id,group:watch.isGroup)
            if watch.isGroup {
                TextField(watch.title,text:Binding(get:{name},set:{ name = $0; model.editingName = (id,$0) })).textFieldStyle(.plain).font(.system(size:14,weight:.semibold)).foregroundStyle(Ink.main)
                    .focused($nameFocused).onSubmit { saveName(watch); nameFocused = false }.accessibilityLabel("关注组名称")
                    .measureColumn("details:name")
            } else { Text(model.traffic.title(id)).face(14,.semibold,Ink.main).help(model.traffic.title(id)) }
            Spacer(minLength:0)
            Menu {
                if watch.expected != nil {
                    Button((watch.mutedUntil ?? .distantPast) > Date() ? "恢复提醒" : "今天不提醒") { model.toggleMute(id) }
                }
                Button("重新检测") { model.recheck(id) }
                Button("取消关注") { model.remove(id) }
            } label: { Image(systemName:"ellipsis").face(16).frame(width:26,height:24) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Ink.sub).fixedSize().accessibilityLabel("更多操作")
        }.padding(.horizontal,12).frame(height:28).measureColumn("pane:header").padding(.top,-4).padding(.bottom,4)
    }
    @ViewBuilder private func item(_ watch: Watch) -> some View {
        let exits = model.currentExits(watch), result = model.routing.results[id]
        VStack(spacing:0) {
            if exits.isEmpty {
                row { label("现在"); Text("不确定").face(13); Spacer(minLength:0) }.opacity(0.48)
            } else {
                ForEach(Array(exits.enumerated()),id:\.element.key) { index,exit in
                    currentRow(exit,index:index,result:result)
                }
            }
            baselineRow(watch,exits:exits,result:result)
            membershipRow(watch)
            if result?.alert != true,let recent = model.routing.records.recent[watch.linkToken],
               Date().timeIntervalSince(recent.end ?? recent.start) < 7*86400,let exit = recent.actual.first {
                row {
                    label("走错")
                    Flag(code:exit.region,size:17)
                    Text(ExitName.label(exit.node,region:exit.region)).face(14,.semibold,Ink.main).help(exit.node)
                    Spacer(minLength:0)
                    Text(recentTime(recent.start)).face()
                }
            }
        }.animation(Motion.page(reduced:reduce),value:watch.expected).padding(.bottom,16).id("details-bottom-"+watch.linkToken).measureColumn("details:content")
    }
    private func currentRow(_ exit: ActualExit,index:Int,result:RouteResult?) -> some View {
        let wrong = result?.highlighted.contains(exit) == true
        let ip = exit.node == direct ? "" : (exit.location?.ip ?? "不确定")
        let names = ExitName.labels(result?.actual ?? [exit])
        let title = names[exit.node] ?? ExitName.label(exit.node,region:exit.region)
        return row {
            label(index == 0 ? "现在" : "")
            Flag(code:exit.region,size:17).measureColumn("details:actual-\(index):flag")
            Text(title).face(14,.semibold,wrong ? Ink.alert : Ink.main)
                .frame(maxWidth:.infinity,alignment:.leading).help(exit.node).measureColumn("details:actual-\(index):node")
            AddressText(text:ip,width:compact ? 105 : 148,color:wrong ? Ink.alert : Ink.sub).measureColumn("details:actual-\(index):ip")
        }.opacity(!wrong && (result?.dim == true || model.nodes(id).isEmpty) ? 0.48 : 1)
            .accessibilityElement(children:.ignore).accessibilityLabel("现在 "+exit.node+" "+ip+(wrong ? "，走错" : ""))
    }
    @ViewBuilder private func baselineRow(_ watch:Watch,exits:[ActualExit],result:RouteResult?) -> some View {
        if let expected = watch.expected {
            let missing = result?.status == .missing
            let region = watch.baselineRegion
            let inlineIP = region.isEmpty && expected.isIP
            let help = expected.label+"，"+(missing ? "基准节点已不存在" : hint(expected))
            Button { model.navigate(.baseline(id)) } label: {
                row {
                    label("基准")
                    Flag(code:region,size:17).measureColumn("details:expected:flag")
                    Text(inlineIP ? expected.label : baselineName(expected,region)).face(14,.semibold,Ink.main)
                        .truncationMode(inlineIP ? .middle : .tail).help(expected.label)
                        .frame(maxWidth:.infinity,alignment:.leading).measureColumn("details:expected:value")
                    if missing { Text("已失效").face(13,.regular,Ink.alert) }
                    else if !inlineIP,let ip = watch.baselineLocation?.ip {
                        AddressText(text:ip,width:compact ? 105 : 148)
                    }
                    chevron.measureColumn("details:chevron")
                }
            }.measureColumn("action:base").help(help).accessibilityLabel("基准 "+help+"，更改基准")
            reminder(watch,result:result).transition(.opacity)
        } else {
            row {
                label("基准")
                Spacer(minLength:0)
                Button { model.useCurrent(id) } label: {
                    Text("设为现在").face(13,.medium,.white).padding(.horizontal,12).frame(height:26)
                        .background(Ink.purple,in:RoundedRectangle(cornerRadius:7)).fixedSize()
                }.disabled(exits.isEmpty).opacity(exits.isEmpty ? 0.35 : 1)
                    .accessibilityLabel("设为现在").measureColumn("action:now")
                Button { model.navigate(.baseline(id)) } label: { chevron.frame(width:14,height:24).fixedSize() }.accessibilityLabel("选择其他基准").measureColumn("action:base")
            }
        }
    }
    private func baselineName(_ value:Expectation,_ region:String) -> String {
        if case .node(let n) = value { return ExitName.label(n,region:region) }
        return Region.name(region)
    }
    private func membershipRow(_ watch:Watch) -> some View {
        let members = watch.members ?? [id]
        let apps = members.filter { $0.host == nil }
        let icons = apps.isEmpty ? Array(members.prefix(1)) : Array(apps.prefix(5))
        return Button { model.navigate(.members(id)) } label: {
            row {
                label("包含")
                HStack(spacing:compact ? 4 : 7) {
                    ForEach(icons,id:\.self) { member in SubjectIcon(model:model,id:member,size:18) }
                }
                Spacer(minLength:0)
                Image(systemName:"plus").face(15).frame(width:16)
            }
        }.measureColumn("details:members").accessibilityLabel("包含，"+members.map { model.traffic.title($0) }.joined(separator:"、")+"，改成员")
    }
    private func reminder(_ watch: Watch,result: RouteResult?) -> some View {
        let muted = (watch.mutedUntil ?? .distantPast) > Date()
        let help = (system.permission != .authorized ? "系统通知未开启。" : "")+(system.loginEnabled ? "关窗后也提醒，随开机启动。" : "关窗后也提醒。")+"关窗后会访问 Cloudflare 或组内域名来测出口。不经过 Clash 的流量看不到。"
        return row {
            label("提醒")
            Spacer(minLength:0)
            if system.permission != .authorized {
                Button("去开启") { system.openNotificationSettings() }.face(13,.medium,Ink.purple).accessibilityLabel("去开启系统通知")
            }
            if muted { Image(systemName:"bell.slash").face(13).accessibilityLabel("今天已静音").measureColumn("details:mute") }
            Toggle(isOn:Binding(get:{watch.reminders != false},set:{ model.setReminders($0,for:id) })) { EmptyView() }
                .toggleStyle(PulseToggle(showsLabel:false)).accessibilityLabel("走错时提醒").accessibilityHint(help)
                .padding(.trailing,0.5)
        }.help(help)
    }
    private func recentTime(_ date:Date) -> String {
        if Calendar.current.isDateInToday(date) { return clockLabel(date) }
        if Calendar.current.isDateInYesterday(date) { return "昨天" }
        return date.formatted(.dateTime.month().day())
    }
    private func hint(_ expectation: Expectation) -> String { if case .ip = expectation { return "IP 变了就提醒" }; return "换了节点才提醒" }
    private func label(_ text: String,bright: Bool = false) -> some View { Text(text).face(13,bright ? .medium : .regular,bright ? Ink.main : Ink.sub).frame(width:compact ? 48 : 63,alignment:.leading).measureColumn("label:"+text) }
    private var chevron: some View { Image(systemName:"chevron.right").face(10,.regular,Ink.weak) }
    private func row<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        HStack(spacing:compact ? 6 : 12,content:content).padding(.horizontal,12).frame(height:36).contentShape(Rectangle())
    }
}

private struct MemberRow: View {
    @ObservedObject var model: Monitor
    let watch: Watch
    let member: Subject
    @State private var pointerInside = false
    var body: some View {
        #if INTERACTION
        let hover = pointerInside || model.previewMember == member
        #else
        let hover = pointerInside
        #endif
        let rows = model.traffic.rows.filter { c in member.host.map { c.connection.host == $0 || c.connection.host.hasSuffix("."+$0) } ?? member.matches(c.connection) }
        HStack(spacing:12) {
            SubjectIcon(model:model,id:member)
            let title = (member.host != nil && watch.isGroup ? "*." : "")+model.traffic.title(member)
            Text(title).face(14,.semibold,Ink.main).measureColumn("member:"+member.name)
            Spacer(minLength:0)
            ExitIcons(codes:Set(rows.map(\.connection.node)).sorted().prefix(3).map { model.evidence.region($0) },
                      overlap:3,columnKey:"member:"+member.name)
            if (watch.members ?? []).count > 1 {
                Button { model.removeMember(member,from:watch.id) } label: { Image(systemName:"xmark").face(11).frame(width:16,height:24) }
                    .opacity(hover ? 1 : 0.001).allowsHitTesting(hover).accessibilityLabel("移除 "+member.name)
            }
        }.padding(.horizontal,12).frame(height:36).contentShape(Rectangle()).background(hover ? Ink.line : .clear,in:RoundedRectangle(cornerRadius:7))
            .onHover { if pointerInside != $0 { pointerInside = $0 } }.measureColumn("memberRow:"+member.name)
            .help(memberHint(rows)).accessibilityElement(children:.contain).accessibilityHint(memberHint(rows))
    }
    private func memberHint(_ rows:[Line]) -> String {
        let browser = ["Safari","Google Chrome","Firefox","Microsoft Edge","Arc","Brave Browser"].contains(member.name)
        return "连接 \(rows.count) 条，"+Set(rows.map(\.connection.node)).sorted().joined(separator:"、")+(browser ? "。浏览器打开的所有网页都会算进这一组，建议改加域名。" : "")+(watch.isGroup && member.host != nil ? "。含子域名" : "")

    }
}

struct PaneScroll<Content: View>: View {
    let key: String
    @ViewBuilder let content: () -> Content
    @State private var moreBelow = false
    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                content().background(GeometryReader { content in
                    Color.clear.preference(key:PaneOverflow.self,value:max(0,content.frame(in:.named(key)).maxY-viewport.size.height))
                })
            }.coordinateSpace(name:key).scrollIndicators(.never).frame(width:viewport.size.width,height:viewport.size.height)
                .measureColumn(key+":viewport")
                .onPreferenceChange(PaneOverflow.self) { let more = $0 > 0.5; if moreBelow != more { moreBelow = more } }
                .overlay(alignment:.bottom) { if moreBelow { LinearGradient(colors:[Ink.bg.opacity(0),Ink.bg],startPoint:.top,endPoint:.bottom).frame(height:24).allowsHitTesting(false).accessibilityHidden(true).measureColumn(key+":fade") } }
        }
    }
}
private struct PaneOverflow: PreferenceKey {
    static var defaultValue = CGFloat.zero
    static func reduce(value: inout CGFloat,nextValue: () -> CGFloat) { value = max(value,nextValue()) }
}

// SwiftUI recreates a destination on return. Capture the clip view's exact
// offset when leaving, and restore only after its replacement has laid out.
private struct SearchListAnchor:NSViewRepresentable {
    let model:Monitor
    let page:WatchPage
    final class Anchor:NSView {
        weak var monitor:Monitor?
        var page:WatchPage = .apps
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil,let model = self.monitor, model.page == self.page,
                      let list = self.enclosingScrollView else { return }
                model.searchList = list
                guard let saved = model.savedSearch[self.page], saved.offset > 0, saved.query == model.search else { return }
                list.layoutSubtreeIfNeeded()
                let maxY = max(0,(list.documentView?.bounds.height ?? 0)-list.contentView.bounds.height)
                list.contentView.scroll(to:NSPoint(x:0,y:min(maxY,saved.offset)))
                list.reflectScrolledClipView(list.contentView)
            }
        }
    }
    func makeNSView(context:Context) -> Anchor {
        let view = Anchor()
        view.monitor = model; view.page = page
        return view
    }
    func updateNSView(_ view:Anchor,context:Context) {}
}
