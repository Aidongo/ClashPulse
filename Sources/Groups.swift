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
            Text("↓ "+volume(day.download)).foregroundStyle(Ink.sub)
            Text("↑ "+volume(day.upload)).foregroundStyle(Ink.sub)
        }.font(.system(size:compact ? 12 : 13)).monospacedDigit().lineLimit(1)
            .help("只统计经过 Clash 的流量，包括直连。不等于机场套餐用量。")
            .accessibilityLabel("今日流量 "+volume(day.total)+" 下载 "+volume(day.download)+" 上传 "+volume(day.upload))
    }
}

struct RouteBadge: View {
    let watch: Watch
    let result: RouteResult
    var compact = false
    private var expectedRegion: String {
        if case .node(let node) = watch.expected { return Region.code(node) }
        if case .ip(let ip) = watch.expected { return watch.reference?.first(where:{$0.ip == ip})?.region ?? "" }
        return ""
    }
    var body: some View {
        let actual = result.wrong.first ?? result.actual.first
        HStack(spacing:7) {
            if result.status == .missing { Text("基准节点\n已不存在").font(.system(size:10.5,weight:.medium)).foregroundStyle(Ink.amber).lineLimit(2).fixedSize() }
            else if result.status != .unverified, let actual {
                if !result.wrong.isEmpty {
                    if expectedRegion == actual.region, case .node(let expected) = watch.expected, expected != actual.node {
                        Text("节点不同").face(11,.medium,Ink.amber)
                    } else {
                        HStack(spacing:5) {
                            if !expectedRegion.isEmpty { Flag(code:expectedRegion,size:16) }
                            Image(systemName:"arrow.right").face(13,.medium,Ink.amber)
                        }
                    }
                } else if result.status == .ipChanged { Text("IP 已更换").face(11,.medium,Ink.amber) }
                else if case .node(let node) = watch.expected, node != direct {
                    Text(Region.label(node)).face(compact ? 10 : 12).help(Region.label(node))
                        .frame(maxWidth:100,alignment:.trailing)
                }
            }
            ZStack {
                if let actual, !actual.region.isEmpty {
                    Flag(code:actual.region,size:16).measureColumn(watch.linkToken+":icon:0")
                }
            }.frame(width:16,height:16).measureColumn(watch.linkToken+":flag")
            AddressText(text:actual.map { $0.node == direct ? "直连" : $0.location?.ip ?? "不确定" } ?? "—",
                        color:result.wrong.isEmpty ? Ink.sub : Ink.main).measureColumn(watch.linkToken+":ip")
        }.help(result.actual.map { Region.label($0.node)+" "+($0.location?.ip ?? "不确定") }.joined(separator:"\n"))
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
        case .add,.join: WatchSearch(model:model,page:page)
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
                        AppIcon(name:title,path:model.traffic.icons[app]).padding(.horizontal,2)
                        Text(title).face(14,.semibold,Ink.main).frame(width:nameWidth,alignment:.leading).help(title)
                        GeometryReader { g in
                            let scale = Double(g.size.width)/max(1,top.first?.value.total ?? 1)
                            HStack(spacing:2) {
                                if usage.proxy > 0 { Capsule().fill(Ink.purple).frame(width:max(0,usage.proxy*scale-(usage.local > 0 ? 2 : 0))) }
                                if usage.local > 0 { Capsule().fill(Ink.bar).frame(width:usage.local*scale) }
                            }
                        }.frame(height:4)
                        Text(volume(usage.total)).face().frame(width:62,alignment:.trailing)
                    }.padding(.horizontal,12).frame(height:34).contentShape(Rectangle())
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
                if case .join = page {
                    Button { model.escape() } label: { Image(systemName:"chevron.left").face(12) }.accessibilityLabel("返回")
                }
                Image(systemName:"magnifyingglass").face(14)
                ZStack(alignment:.leading) {
                    if model.search.isEmpty { Text(page == .add ? "应用或域名" : "加入 "+(model.pageWatch?.title ?? "")).face(14,.regular,Ink.weak) }
                    QueryInput(model:model).frame(height:20)
                }
            }.padding(.horizontal,12).frame(height:32).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                .padding(.bottom,4).measureColumn("search:header")
            ScrollViewReader { proxy in
                PaneScroll(key:"search") {
                    LazyVStack(spacing:0) {
                        ForEach(Array(candidates.enumerated()),id:\.element.id) { index,item in
                            let preset = item.id == Monitor.gptID
                            let title = preset ? "GPT" : model.traffic.title(item.id)
                            Button { model.chooseCandidate(item.id) } label: {
                                HStack(spacing:12) {
                                    SubjectIcon(model:model,id:item.id,group:preset)
                                    Text(title).face(14,.semibold,Ink.main).help(title)
                                    if preset { Text("ChatGPT 和相关域名").face(12.5,.regular,Ink.weak) }
                                    Spacer(minLength:0)
                                    if model.cursor == index { Image(systemName:"return").face(11) }
                                    if let node = item.node { Flag(code:model.evidence.region(node),size:17) }
                                }.padding(.horizontal,12).frame(height:34).contentShape(Rectangle())
                                    .background(model.cursor == index ? Ink.line : .clear,in:RoundedRectangle(cornerRadius:7))
                            }.id(item.id).measureColumn("candidate:\(index)").onHover { if $0 && model.page == page && model.cursor != index { model.cursor = index } }
                                .accessibilityLabel(preset ? "GPT，ChatGPT 和相关域名，添加关注" : title+"，"+(item.node.map(Region.label) ?? "不确定")+"，加入")
                        }
                        if candidates.isEmpty { Text("输入完整域名也可以添加").face(12.5).padding(12) }
                    }
                }.onChange(of:model.search) { if let first = candidates.first { proxy.scrollTo(first.id,anchor:.top) } }
                .onChange(of:model.cursor) { if candidates.indices.contains(model.cursor) { proxy.scrollTo(candidates[model.cursor].id) } }
            }
        }.padding(.horizontal,20).padding(.top,8)
    }
}

struct SubjectIcon: View {
    @ObservedObject var model: Monitor
    let id: Subject
    var group = false
    var body: some View {
        Group {
            if group { GroupGlyph().foregroundStyle(Ink.sub).frame(width:18,height:18) }
            else if id.host != nil { Flag(code:"",size:18) }
            else { AppIcon(name:model.traffic.title(id),path:model.traffic.icons[id.name],size:20) }
        }.frame(width:18,height:20)
    }
}

struct WatchSettings: View {
    @ObservedObject var model: Monitor
    @ObservedObject var system: SystemServices
    let id: Subject
    let page: WatchPage
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var name = ""
    @State private var ip = ""
    @State private var typingIP = false
    @FocusState private var nameFocused: Bool
    @FocusState private var ipFocused: Bool
    private var watch: Watch? { model.watches.first { $0.id == id } }
    private func back(_ title: String,_ page: String) -> some View {
        HStack(spacing:16) {
            Button { model.escape() } label: { HStack(spacing:5) { Image(systemName:"chevron.left").face(12); Text(title).face(13,.medium) } }
                .accessibilityLabel("返回 "+title)
            Text(page).face(15,.semibold,Ink.main).fixedSize()
            Spacer(minLength:0)
            if page == "包含" { Button { model.navigate(.join(id,viaMembers:true)) } label: { Image(systemName:"plus").face(15) }.accessibilityLabel("加入成员").measureColumn("action:join") }
        }.padding(.horizontal,12).frame(height:28).measureColumn("pane:header").padding(.top,-4).padding(.bottom,4)
    }
    var body: some View {
        if let watch {
            VStack(spacing:0) {
                switch page {
                case .item:
                    title(watch)
                    PaneScroll(key:"details") { item(watch) }
                case .baseline:
                    back(watch.title,"基准")
                    PaneScroll(key:"baseline") { baseline(watch) }
                case .nodes:
                    back("基准","其他节点")
                    PaneScroll(key:"nodes") { nodes(watch) }
                case .members:
                    back(watch.title,"包含")
                    PaneScroll(key:"members") { members(watch) }
                default: EmptyView()
                }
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
                TextField(watch.title,text:Binding(get:{name},set:{ name = $0; model.editingName = (id,$0) })).textFieldStyle(.plain).font(.system(size:15,weight:.semibold)).foregroundStyle(Ink.main)
                    .focused($nameFocused).onSubmit { saveName(watch); nameFocused = false }.accessibilityLabel("关注组名称")
                    .measureColumn("details:name")
            } else { Text(model.traffic.title(id)).face(15,.semibold,Ink.main).help(model.traffic.title(id)) }
            Spacer(minLength:0)
            Menu {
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
            if result?.status != .wrong, let recent = model.routing.records.recent[watch.linkToken], Date().timeIntervalSince(recent.end ?? recent.start) < 7*86400 {
                Text("最近走错 "+recent.start.formatted(.dateTime.month().day().hour().minute())+" · "+recent.actual.map { Region.label($0.node) }.joined(separator:"、"))
                    .face(11).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.top,8)
            }
        }.animation(Motion.page(reduced:reduce),value:watch.expected).padding(.bottom,16).id("details-bottom-"+watch.linkToken).measureColumn("details:content")
    }
    private func currentRow(_ exit: ActualExit,index:Int,result:RouteResult?) -> some View {
        let wrong = result?.wrong.contains(exit) == true
        let ip = exit.node == direct ? "" : (exit.location?.ip ?? "不确定")
        let description = "现在 "+Region.label(exit.node)+" "+ip+(wrong ? "，走错" : "")
        return row {
            label(index == 0 ? "现在" : "")
            Flag(code:exit.region,size:17).measureColumn("details:actual-\(index):flag")
            Text(Region.label(exit.node)).face(14,.semibold,wrong ? Ink.amber : Ink.main)
                .frame(maxWidth:.infinity,alignment:.leading).truncationMode(.tail).help(exit.node).measureColumn("details:actual-\(index):node")
            AddressText(text:ip,width:compact ? 105 : 148,color:wrong ? Ink.main : Ink.sub).measureColumn("details:actual-\(index):ip")
        }.opacity(result?.dim == true || model.nodes(id).isEmpty ? 0.48 : 1)
            .accessibilityElement(children:.ignore).accessibilityLabel(description)
    }
    @ViewBuilder private func baselineRow(_ watch:Watch,exits:[ActualExit],result:RouteResult?) -> some View {
        if let expected = watch.expected {
            Button { model.navigate(.baseline(id)) } label: {
                row {
                    label("基准")
                    Flag(code:expectedRegion(watch),size:17).measureColumn("details:expected:flag")
                    let missing = result?.status == .missing
                    let hintText = missing ? "基准节点已不存在" : hint(expected)
                    let info = Text(hintText).face(12,.regular,missing ? Ink.amber : Ink.sub)
                    VStack(alignment:.leading,spacing:1) {
                        baselineValue(expected,bright:true)
                        if compact { info }
                    }.frame(maxWidth:.infinity,alignment:.leading).measureColumn("details:expected:value")
                    if !compact { info.fixedSize() }
                    chevron.measureColumn("details:chevron")
                }
            }.measureColumn("action:base").accessibilityLabel("基准 "+expected.label+"，"+(result?.status == .missing ? "基准节点已不存在" : hint(expected))+"，更改基准")
            reminder(watch,result:result)
                .transition(reduce ? .opacity : .opacity.combined(with:.scale(scale:0.98,anchor:.top)))
        } else {
            row {
                label("基准")
                if let current = exits.first {
                    HStack(spacing:compact ? 4 : 12) {
                        Flag(code:current.region,size:17)
                        baselineValue(current.suggestedBaseline,bright:false)
                    }.opacity(0.42).layoutPriority(1)
                }
                Spacer(minLength:0)
                Button { model.useCurrent(id) } label: {
                    Text("以现在为准").face(13,.medium,.white).padding(.horizontal,compact ? 7 : 12).frame(height:28)
                        .background(Ink.purple,in:RoundedRectangle(cornerRadius:7)).fixedSize()
                }.disabled(exits.isEmpty).opacity(exits.isEmpty ? 0.35 : 1)
                    .accessibilityLabel("以现在为准").measureColumn("action:now")
                Button { model.navigate(.baseline(id)) } label: { chevron.frame(width:compact ? 10 : 14,height:24).fixedSize() }.accessibilityLabel("选择其他基准").measureColumn("action:base")
            }
        }
    }
    @ViewBuilder private func membershipRow(_ watch:Watch) -> some View {
        Rectangle().fill(Ink.line).frame(height:1).padding(.horizontal,12).padding(.vertical,4)
        let members = watch.members ?? [id]
        Button { model.navigate(members.count == 1 ? .join(id,viaMembers:false) : .members(id)) } label: {
            row {
                label("包含")
                HStack(spacing:compact ? 4 : 7) { ForEach(Array(members.prefix(5)),id:\.self) { member in SubjectIcon(model:model,id:member) } }
                Text(members.count == 1 ? model.traffic.title(members[0]) : "\(members.count) 项").face(12.5,.regular,Ink.weak).truncationMode(.tail)
                Spacer(minLength:0)
                if members.count == 1 { Text("加入更多").face(13) }
                chevron
            }
        }.measureColumn("details:members").accessibilityLabel("包含，"+members.map { model.traffic.title($0) }.joined(separator:"、")+"，"+(members.count == 1 ? "加入更多" : "查看成员"))
    }
    private func reminder(_ watch: Watch,result: RouteResult?) -> some View {
        row {
            label("提醒")
            Text(system.permission != .authorized ? "系统通知未开启" : system.loginEnabled ? "关窗后也提醒，随开机启动" : "关窗后也提醒")
                .font(.system(size:12.5)).foregroundStyle(Ink.weak).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            if system.permission != .authorized {
                Button("去开启") { system.openNotificationSettings() }.face(12,.medium,Ink.purple).accessibilityLabel("去开启系统通知")
            }
            if result?.status == .wrong || (watch.mutedUntil ?? .distantPast) > Date() {
                Button((watch.mutedUntil ?? .distantPast) > Date() ? "今天已静音" : "今天不提醒") { model.toggleMute(id) }.face(12).fixedSize().measureColumn("details:mute").accessibilityHint("再次点击恢复今天的提醒")
            }
            Toggle(isOn:Binding(get:{watch.reminders != false},set:{ model.setReminders($0,for:id) })) { EmptyView() }
                .toggleStyle(PulseToggle(showsLabel:false)).accessibilityLabel("走错时提醒")
                // Match the glyphs’ visible edge, including their right side bearing.
                .padding(.trailing,0.5)
        }.help("关窗后会访问 Cloudflare 或组内域名来测出口。不经过 Clash 的流量看不到。")
    }
    @ViewBuilder private func baselineValue(_ value: Expectation,bright: Bool) -> some View {
        let color = bright ? Ink.main : Ink.sub
        switch value {
        case .ip(let address) where address.count > 18:
            Text(address).font(.system(size:compact ? 11 : 13)).monospacedDigit()
                .foregroundStyle(color).fixedSize(horizontal:false,vertical:true).help(address)
        default:
            Text(value.label).face(compact && !bright ? 11.5 : 13,bright ? .medium : .regular,color)
                .minimumScaleFactor(0.8).help(value.label)
        }
    }
    private func baseline(_ watch: Watch) -> some View {
        let exits = model.currentExits(watch)
        let manual = watch.manualAddress(exits)
        let usual = model.recommendedNode(watch,exits:exits)
        return VStack(spacing:0) {
            ForEach(exits,id:\.key) { exit in
                if exit.node == direct {
                    option("直连",expected:.node(direct),watch:watch,region:direct,detail:"")
                } else {
                    if let ip = exit.location?.ip { option("现在的 IP",expected:.ip(ip),watch:watch,region:exit.region,detail:"IP 变了就提醒") }
                    option("现在的节点",expected:.node(exit.node),watch:watch,region:exit.region,detail:"换了节点才提醒")
                }
            }
            if let usual {
                option("常用节点",expected:.node(usual.node),watch:watch,region:Region.code(usual.node),detail:"近 7 天占 \(Int((usual.share*100).rounded()))%")
            }
            Button { model.navigate(.nodes(id)) } label: {
                row {
                    label("其他节点",bright:true)
                    Spacer(minLength:0)
                    if case .node(let node) = watch.expected, !exits.contains(where:{$0.node == node}), node != usual?.node {
                        Text(Region.label(node)).face(13).help(node)
                        checkmark(true)
                    }
                    chevron
                }
            }.accessibilityLabel("其他节点").measureColumn("action:nodes")
            if typingIP {
                row {
                    label("输入 IP",bright:true)
                    VStack(alignment:.leading,spacing:3) {
                        TextField("IPv4 或 IPv6",text:Binding(get:{ ip },set:{ value in
                            guard value != ip else { return }
                            ip = value
                            if !model.inputError.isEmpty { model.inputError = "" }
                        })).textFieldStyle(.plain).focused($ipFocused).font(.system(size:13)).foregroundStyle(Ink.main)
                            .onAppear { ipFocused = true }
                            .onSubmit { model.setBaseline(.ip(ip),for:id) }.accessibilityLabel("输入基准 IP")
                            .padding(6).background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:6))
                            .overlay(RoundedRectangle(cornerRadius:6).stroke(model.inputError.isEmpty ? Ink.purple : Ink.amber,lineWidth:1))
                        if !model.inputError.isEmpty { Text(model.inputError).face(11,.regular,Ink.amber).measureColumn("ip:error") }
                    }.padding(.vertical,4)
                    if model.inputError.isEmpty && watch.expected == .ip(ip) { checkmark(true) }
                }
            } else {
                Button {
                    model.returnTask?.cancel()
                    if case .ip(let value) = watch.expected { ip = value }
                    typingIP = true
                } label: {
                    row {
                        label("输入 IP",bright:true)
                        if let manual { baselineValue(.ip(manual),bright:false) }
                        Spacer(minLength:0)
                        checkmark(manual != nil)
                    }
                }.accessibilityLabel("输入 IP "+(manual ?? "")).measureColumn("action:ip")
            }
            if watch.expected != nil {
                Button { model.setBaseline(nil,for:id) } label: { row { Text("不设基准").face(14,.medium); Spacer(minLength:0) } }.accessibilityLabel("不设基准").measureColumn("action:none")
            }
        }.padding(.bottom,16)
    }
    private func checkmark(_ visible: Bool) -> some View {
        Image(systemName:"checkmark").face(13,.semibold,Ink.purple).opacity(visible ? 1 : 0).frame(width:16)
    }
    private func option(_ title: String,expected: Expectation,watch: Watch,region: String,detail: String) -> some View {
        Button { model.setBaseline(expected,for:id) } label: {
            row {
                label(title,bright:true)
                Flag(code:region,size:17)
                VStack(alignment:.leading,spacing:1) {
                    if expected != .node(direct) { baselineValue(expected,bright:false) }
                    if compact && !detail.isEmpty { Text(detail).face(11) }
                }.frame(maxWidth:.infinity,alignment:.leading)
                if !compact { Text(detail).face(12).fixedSize() }
                checkmark(watch.expected == expected)
            }
        }.measureColumn("option:"+expected.label).accessibilityLabel(title+" "+expected.label+"，"+detail+(watch.expected == expected ? "，已选中" : ""))
    }
    private func nodes(_ watch: Watch) -> some View {
        VStack(spacing:0) {
            ForEach(Array((model.catalog ?? model.traffic.activeNodes).union([direct])).sorted(),id:\.self) { node in
                Button { model.setBaseline(.node(node),for:id) } label: {
                    row { Flag(code:Region.code(node),size:17); Text(Region.label(node)).face(14,.semibold,Ink.main).help(node); Spacer(minLength:0)
                        Image(systemName:"checkmark").face(13,.semibold,Ink.purple).opacity(watch.expected == .node(node) ? 1 : 0) }
                }.measureColumn("option:"+node).accessibilityLabel(Region.label(node)+(watch.expected == .node(node) ? "，已选中" : ""))
            }
        }.padding(.bottom,16)
    }
    private func members(_ watch: Watch) -> some View {
        let members = watch.members ?? [id]
        return VStack(spacing:0) {
            ForEach(members,id:\.self) { member in MemberRow(model:model,watch:watch,member:member) }
            if members.contains(where:{ ["Safari","Google Chrome","Firefox","Microsoft Edge","Arc","Brave Browser"].contains($0.name) && $0.host == nil }) {
                Text("浏览器打开的所有网页都会算进这一组，建议改加域名。")
                    .font(.system(size:11)).foregroundStyle(Ink.sub).fixedSize(horizontal:false,vertical:true).padding(12)
            }
        }.padding(.bottom,16).id("members-bottom-"+watch.linkToken)
    }
    private func expectedRegion(_ watch: Watch) -> String {
        if case .node(let n) = watch.expected { return n == direct ? direct : Region.code(n) }
        if case .ip(let ip) = watch.expected { return (model.currentExits(watch).compactMap(\.location)+(watch.reference ?? [])).first(where:{$0.ip == ip})?.region ?? "" }
        return ""
    }
    private func hint(_ expectation: Expectation) -> String { if case .ip = expectation { return "IP 变了就提醒" }; return "换了节点才提醒" }
    private func label(_ text: String,bright: Bool = false) -> some View { Text(text).face(13,bright ? .medium : .regular,bright ? Ink.main : Ink.sub).frame(width:76,alignment:.leading).measureColumn("label:"+text) }
    private var chevron: some View { Image(systemName:"chevron.right").face(10,.regular,Ink.weak) }
    private func row<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        HStack(spacing:compact ? 6 : 12,content:content).padding(.horizontal,12).frame(minHeight:34).contentShape(Rectangle())
    }
}

private struct MemberRow: View {
    @ObservedObject var model: Monitor
    let watch: Watch
    let member: Subject
    @State private var hover = false
    var body: some View {
        let rows = model.traffic.rows.filter { c in member.host.map { c.connection.host == $0 || c.connection.host.hasSuffix("."+$0) } ?? member.matches(c.connection) }
        HStack(spacing:12) {
            SubjectIcon(model:model,id:member)
            Text(model.traffic.title(member)).face(14,.semibold,Ink.main).truncationMode(.tail).help(model.traffic.title(member)).measureColumn("member:"+member.name)
            if member.host != nil { Text("含子域名").face(11,.regular,Ink.weak) }
            Spacer(minLength:0)
            ExitIcons(codes:Set(rows.map(\.connection.node)).sorted().prefix(3).map { model.evidence.region($0) },
                      overlap:3,columnKey:"member:"+member.name)
            Text("\(rows.count) 条").face(12).fixedSize().accessibilityLabel("连接 \(rows.count) 条，"+Set(rows.map(\.connection.node)).sorted().joined(separator:"、"))
            if (watch.members ?? []).count > 1 {
                Button { model.removeMember(member,from:watch.id) } label: { Image(systemName:"xmark").face(11).frame(width:16,height:24) }
                    .opacity(hover ? 1 : 0.001).allowsHitTesting(hover).accessibilityLabel("移除 "+member.name)
            }
        }.padding(.horizontal,12).frame(height:34).contentShape(Rectangle()).onHover { if hover != $0 { hover = $0 } }.measureColumn("memberRow:"+member.name)
            .accessibilityElement(children:.contain)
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
