import SwiftUI

extension Monitor {
    func edit(_ watch: Watch) {
        resetInspection(); adding = false; editorError = ""; editing = watch
        system.refreshPermission(); system.refreshLogin()
        catalogAt = -.infinity; reschedule()
    }
    func newGroup() {
        edit(Watch(id:.group(UUID().uuidString),groupName:"",members:[]))
    }
    func apply(_ draft: Watch) {
        var draft = draft
        let name = draft.title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !draft.isGroup || (!name.isEmpty && !(draft.members ?? []).isEmpty) else {
            editorError = "请填写组名并添加成员"; return
        }
        if case .ip(let ip) = draft.expected {
            guard let normalized = normalizedIP(ip) else { editorError = "请输入有效的 IPv4 或 IPv6"; return }
            draft.expected = .ip(normalized)
        }
        if case .node(let node) = draft.expected, node.isEmpty { editorError = "请选择节点"; return }
        let index = watches.firstIndex { $0.id == draft.id }
        if draft.isGroup { draft.groupName = name }
        if draft.expected != index.flatMap({watches[$0].expected}) {
            draft.reference = traffic.rows.filter { draft.matches($0.connection) }.compactMap { evidence.resolve($0.connection.host,node:$0.connection.node).location }
            system.withdraw([draft.linkToken]); routing.reset(draft,at:Date())
        }
        if draft.reminders == false { routing.cancelPending(draft) }
        if let index { watches[index] = draft } else { watches.append(draft) }
        if draft.expected != nil { system.firstExpectation() }
        traffic.groupNames[draft.id.name] = draft.isGroup ? draft.title : nil
        editing = nil; save(); catalogAtReset(); reschedule(); onChange?()
    }
    private func catalogAtReset() { catalogAt = -.infinity }
    func mute(_ token: String, at date: Date = Date(), calendar: Calendar = .current) {
        guard let index = watches.firstIndex(where:{$0.linkToken == token}) else { return }
        watches[index].mutedUntil = calendar.dateInterval(of:.day,for:date)!.end
        routing.cancelPending(watches[index])
        save(); system.withdraw([token]); onChange?()
    }
    func clear(all: Bool, at date: Date = Date()) {
        system.withdraw(watches.map(\.linkToken))
        routing = RouteMonitor()
        ledger = Ledger(); ledger.ledgerID = UUID().uuidString; ledger.clearedAt = date; ledger.running = true
        day = ledger.update(nil,at:date)
        if all { watches.removeAll(); focus = nil }
        else {
            for index in watches.indices { watches[index].route = nil }
        }
        save()
        reschedule(); onChange?()
    }
}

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
        return watch.reference?.first?.region ?? ""
    }
    var body: some View {
        let actual = result.wrong.first ?? result.actual.first
        HStack(spacing:7) {
            Group {
                if result.status == .missing { Text("应走的节点\n已不存在").face(10.5,.medium,Ink.amber).lineLimit(2) }
                else if result.status == .unverified { Text("不确定").face() }
                else if let actual {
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
                    else if case .node(let node) = watch.expected, node != direct { Text(Region.label(node)).face(compact ? 10 : 12).help(Region.label(node)) }
                }
            }.lineLimit(1).frame(minWidth:0,maxWidth:100,alignment:.trailing)
            Group {
                if let actual, !actual.region.isEmpty { Flag(code:actual.region,size:16) }
            }.frame(width:32,alignment:.trailing).measureColumn(watch.linkToken+":flag")
            AddressText(text:actual.map { $0.node == direct ? "直连" : $0.location?.ip ?? "不确定" } ?? "—",
                        color:result.wrong.isEmpty ? Ink.sub : Ink.main).measureColumn(watch.linkToken+":ip")
        }.help(result.actual.map { Region.label($0.node)+" "+($0.location?.ip ?? "不确定") }.joined(separator:"\n"))
    }
}

struct GroupEditor: View {
    @ObservedObject var model: Monitor
    @ObservedObject var system: SystemServices
    let maxHeight: Double
    @State var draft: Watch
    @State private var mode: Int
    @State private var node: String
    @State private var ip: String
    @State private var query = ""
    @State private var choosing = false
    @State private var browserWarning = false
    @State private var formHeight = 500.0
    init(model: Monitor, watch: Watch, maxHeight: Double = 580) {
        self.maxHeight = maxHeight
        self.model = model; system = model.system
        _draft = State(initialValue:watch)
        switch watch.expected {
        case .node(let n): _mode = State(initialValue:1); _node = State(initialValue:n); _ip = State(initialValue:"")
        case .ip(let n): _mode = State(initialValue:2); _node = State(initialValue:""); _ip = State(initialValue:n)
        case nil: _mode = State(initialValue:0); _node = State(initialValue:""); _ip = State(initialValue:"")
        }
    }
    private var choices: [Subject] {
        var seen = Set(draft.members ?? [])
        var list = [Subject]()
        if let host = domain(query), seen.insert(.host(host)).inserted { list.append(.host(host)) }
        for row in model.traffic.rows+model.traffic.closed {
            for subject in [Subject.host(row.connection.host),.app(row.connection.process)] {
                if (query.isEmpty || subject.name.localizedCaseInsensitiveContains(query) || model.traffic.title(subject).localizedCaseInsensitiveContains(query)),
                   subject.host == nil || domain(subject.name) != nil, seen.insert(subject).inserted { list.append(subject) }
            }
        }
        return list
    }
    private func add(_ subject: Subject) {
        draft.members = (draft.members ?? [])+[subject]
        if case .app(let name) = subject {
            browserWarning = ["Safari","Google Chrome","Firefox","Microsoft Edge","Arc","Brave Browser"].contains(name)
        }
        query = ""; choosing = false
    }
    private func preset(_ value: String) {
        guard draft.isGroup, (draft.members ?? []).isEmpty,
              ["gpt","chatgpt","openai"].contains(value.lowercased()) else { return }
        draft.members = [.app("ChatGPT")]+["openai.com","chatgpt.com","oaistatic.com","oaiusercontent.com"].map(Subject.host)
    }
    var body: some View {
        ScrollView {
            form.background(GeometryReader { geometry in
                Color.clear.preference(key:EditorHeight.self,value:geometry.size.height)
            })
        }.frame(width:360,height:min(maxHeight,formHeight)).scrollIndicators(.never).panel(11)
            .offset(y:min((maxHeight+64)*0.1,max(0,(maxHeight-min(maxHeight,formHeight))/2)))
            .onPreferenceChange(EditorHeight.self) { if $0 > 0 { formHeight = $0 } }
            .onAppear { system.refreshPermission() }
    }
    private var form: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                if draft.isGroup { GroupGlyph().foregroundStyle(Ink.sub).frame(width:18,height:18) }
                else { Image(systemName:draft.id.host == nil ? "app" : "globe").foregroundStyle(Ink.sub) }
                if draft.isGroup {
                    TextField("组名",text:Binding(get:{draft.groupName ?? ""},set:{draft.groupName = $0; preset($0)}))
                        .textFieldStyle(.plain).font(.system(size:18,weight:.semibold)).accessibilityLabel("组名")
                } else { Text(model.traffic.title(draft.id)).face(18,.semibold,Ink.main) }
            }
            if draft.isGroup {
                Text("成员").face(12,.regular,Ink.weak)
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(draft.members ?? [],id:\.self) { member in
                            HStack(spacing:9) {
                                if member.host != nil { Flag(code:"",size:18) }
                                else { AppIcon(name:model.traffic.title(member),path:model.traffic.icons[member.name],size:18).frame(width:18,height:18) }
                                Text(model.traffic.title(member)).face(14,.medium,Ink.main).measureColumn("editor:"+member.name)
                                Spacer(minLength:0)
                                Text(member.host == nil ? "应用" : "含子域名").face(11,.regular,Ink.weak)
                                Button { draft.members?.removeAll { $0 == member } } label: { Image(systemName:"xmark").face(11) }
                                    .accessibilityLabel("移除 "+member.name)
                            }.frame(height:32)
                        }
                    }
                }.frame(height:min(128,Double((draft.members ?? []).count)*32))
                if choosing {
                    HStack {
                        TextField("应用或域名",text:$query).textFieldStyle(.plain).accessibilityLabel("添加组成员")
                            .onSubmit { if let first = choices.first { add(first) } }
                        Button("添加") { if let first = choices.first { add(first) } }.disabled(choices.isEmpty)
                    }.face()
                    if let first = choices.first { Button(model.traffic.title(first)) { add(first) }.face(12,.medium,Ink.main) }
                    else { Text("没有匹配").face(12) }
                } else {
                    Button { choosing = true } label: { Label("添加应用或域名",systemImage:"plus").face() }
                }
                if browserWarning {
                    Text("浏览器打开的所有网页都会算进这一组，建议改加域名。")
                        .font(.system(size:11)).foregroundStyle(Ink.sub).fixedSize(horizontal:false,vertical:true)
                }
            }
            Text("应走").face(12,.regular,Ink.weak).padding(.top,4)
            Picker("应走",selection:$mode) {
                Text("不设").tag(0); Text("指定节点").tag(1); Text("指定 IP").tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            if mode == 1 {
                Menu {
                    Button("选择节点") { node = "" }
                    ForEach(Array((model.catalog ?? model.traffic.activeNodes).union([direct]).union(node.isEmpty ? [] : [node])).sorted(),id:\.self) { value in
                        Button(Region.label(value)) { node = value }
                    }
                } label: { Text(node.isEmpty ? "选择节点" : Region.label(node)).face(13) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Ink.sub)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,11).frame(height:34)
                    .background(.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                    .overlay(alignment:.trailing) { Image(systemName:"chevron.down").face(9).padding(.trailing,11).allowsHitTesting(false) }
                    .accessibilityLabel("选择节点")
            } else if mode == 2 {
                HStack {
                    TextField("IPv4 或 IPv6",text:$ip).textFieldStyle(.roundedBorder).accessibilityLabel("应走 IP")
                    Button("用当前 IP") { ip = model.exits(draft.id).compactMap { $0.1.location?.ip }.first ?? "" }
                        .disabled(model.exits(draft.id).allSatisfy { $0.1.location == nil })
                }.font(.system(size:12))
            }
            recommendation
            Rectangle().fill(Ink.line).frame(height:1)
            Toggle("走错时提醒，关窗后也提醒",isOn:Binding(get:{draft.reminders != false},set:{draft.reminders = $0}))
                .toggleStyle(PulseToggle()).font(.system(size:13,weight:.medium))
            VStack(alignment:.leading,spacing:3) {
                if system.permission != .authorized { Text("系统通知未开启") }
                Text("开机自动启动，随时可关。不经过 Clash 的流量看不到。")
                Text("关窗后会访问 Cloudflare 或组内域名来测出口。")
            }.font(.system(size:10.5)).foregroundStyle(Ink.weak).fixedSize(horizontal:false,vertical:true)
            if !model.editorError.isEmpty { Text(model.editorError).face(12,.medium,Ink.main) }
            HStack {
                Spacer()
                Button("取消") { model.editing = nil }.keyboardShortcut(.cancelAction).padding(8)
                Button("完成") {
                    draft.expected = mode == 1 ? .node(node) : mode == 2 ? .ip(ip) : nil
                    model.apply(draft)
                }.keyboardShortcut(.defaultAction).padding(.horizontal,14).padding(.vertical,8)
                    .background(Ink.purple,in:RoundedRectangle(cornerRadius:7))
            }.face(13,.medium,Ink.main)
        }.padding(18).frame(width:360)
    }
    @ViewBuilder private var recommendation: some View {
        if let usual = model.routing.records.usage[draft.linkToken]?.recommendation {
            HStack(spacing:6) {
                Flag(code:Region.code(usual.node),size:16)
                Text("常用 \(Region.label(usual.node))，近 7 天占 \(Int(usual.share*100))%").face(11)
                Spacer(minLength:0)
                Button("设为应走") { node = usual.node; mode = 1 }.face(12,.medium,Ink.purple)
            }
        } else { Text("使用时间还不够，暂时无法推荐").face(11,.regular,Ink.weak) }
    }
}

struct GroupDetails: View {
    @ObservedObject var model: Monitor
    let watch: Watch
    private var result: RouteResult? { model.routing.results[watch.id] }
    @State private var moreBelow = false
    private var scrollSpace: String { "details-scroll-"+watch.linkToken }
    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                content.background(GeometryReader { content in
                    Color.clear.preference(key:DetailsOverflow.self,value:max(0,content.frame(in:.named(scrollSpace)).maxY-viewport.size.height))
                })
            }.coordinateSpace(name:scrollSpace).scrollIndicators(.never)
                .frame(width:viewport.size.width,height:viewport.size.height)
                .measureColumn("details:viewport")
                .onPreferenceChange(DetailsOverflow.self) { distance in
                    let more = distance > 0.5
                    if moreBelow != more { moreBelow = more }
                }
                .overlay(alignment:.bottom) {
                    if moreBelow {
                        LinearGradient(colors:[Ink.bg.opacity(0),Ink.bg],startPoint:.top,endPoint:.bottom)
                            .frame(height:24).measureColumn("details:fade").allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
        }
    }
    private var content: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text(watch.title).face(12,.semibold,Ink.main)
                Spacer()
                HStack(spacing:16) {
                    if result?.status == .wrong { Button("今天不提醒") { model.mute(watch.linkToken) }.face(12).measureColumn("details:mute") }
                    Button("编辑") { model.edit(watch) }.face(12).measureColumn("details:edit")
                }
            }.frame(height:20).padding(.bottom,8)
            let expectedNode: String? = { if case .node(let node) = watch.expected { return node }; return nil }()
            let expectedIP: String = { if case .ip(let ip) = watch.expected { return ip }; return expectedNode == direct ? "" : watch.reference?.first?.ip ?? "不确定" }()
            detailRow("应走",node:expectedNode.map(Region.label) ?? (watch.expected == nil ? "不设" : ""),
                      region:expectedNode.map(Region.code) ?? "",ip:expectedIP,key:"expected")
            ForEach(Array((result?.actual ?? []).sorted { (result?.wrong.contains($0) ?? false) && !(result?.wrong.contains($1) ?? false) }.enumerated()),id:\.offset) { index,value in
                detailRow(index == 0 ? "实走" : "",node:Region.label(value.node),region:value.region,
                          ip:value.node == direct ? "" : value.location?.ip ?? "不确定",key:"actual-"+String(index),
                          wrong:result?.wrong.contains(value) == true)
            }
            Rectangle().fill(Ink.line).frame(height:1).padding(.vertical,4)
            ForEach(watch.members ?? [watch.id],id:\.self) { member in
                let rows = model.traffic.rows.filter { c in
                    if let host = member.host { return c.connection.host == host || (watch.isGroup && c.connection.host.hasSuffix("."+host)) }
                    return member.matches(c.connection)
                }
                HStack(spacing:8) {
                    if member.host != nil { Flag(code:"",size:18) }
                    else { AppIcon(name:model.traffic.title(member),path:model.traffic.icons[member.name],size:18).frame(width:18,height:18) }
                    Text(model.traffic.title(member)).face(13,.semibold,Ink.main).measureColumn("member:"+member.name)
                    Spacer(minLength:0)
                    HStack(spacing:-3) {
                        ForEach(Array(Set(rows.map(\.connection.node))).sorted(),id:\.self) { Flag(code:model.evidence.region($0),size:16) }
                    }
                    Text("\(rows.count) 条").face(12)
                }.frame(height:28).measureColumn("memberRow:"+member.name)
            }
            if result?.status != .wrong, let recent = model.routing.records.recent[watch.linkToken] {
                Text("最近走错 "+recent.start.formatted(.dateTime.hour().minute())+" · "+recent.actual.map(\.node).joined(separator:"、"))
                    .face(11).padding(.top,8)
            }
            if let usual = model.routing.records.usage[watch.linkToken]?.recommendation, watch.expected != .node(usual.node) {
                HStack {
                    Text("常用 "+Region.label(usual.node)).face(11)
                    Button("设为应走") { var w = watch; w.expected = .node(usual.node); model.apply(w) }.face(11,.medium,Ink.purple)
                }.padding(.top,6)
            }
            Color.clear.frame(height:16).id("details-bottom-"+watch.linkToken)
        }.padding(.horizontal,32).padding(.top,16).measureColumn("details:content")
    }
    private func detailRow(_ label: String,node: String,region: String,ip: String,key: String,wrong: Bool = false) -> some View {
        HStack(spacing:7) {
            Text(label).face(12).frame(width:30,alignment:.leading)
            Flag(code:region,size:16).frame(width:16).measureColumn("details:"+key+":flag")
            Text(node).face(13,.medium,wrong ? Ink.amber : Ink.main).truncationMode(.tail)
                .frame(maxWidth:.infinity,alignment:.leading).measureColumn("details:"+key+":node").help(node)
            AddressText(text:ip,width:148).measureColumn("details:"+key+":ip")
        }.frame(height:ip.count > 18 ? 32 : 28)
    }

}

private struct EditorHeight: PreferenceKey {
    static var defaultValue = 0.0
    static func reduce(value: inout Double,nextValue: () -> Double) { value = max(value,nextValue()) }
}


private struct DetailsOverflow: PreferenceKey {
    static var defaultValue = CGFloat.zero
    static func reduce(value: inout CGFloat,nextValue: () -> CGFloat) { value = max(value,nextValue()) }
}
