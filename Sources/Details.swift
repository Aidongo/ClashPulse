import SwiftUI

enum DetailTab:String,CaseIterable { case active = "进行中", recent = "最近关闭", blocked = "拦截" }

struct RejectionList: View {
    @ObservedObject var model:Monitor
    let query:String
    @State private var column = Rejection.Column.count
    @State private var ascending = false
    private func age(_ date:Date?) -> String {
        guard let date else { return "—" }
        let seconds = max(0,Int(-date.timeIntervalSinceNow))
        if seconds < 10 { return "刚刚" }
        if seconds < 60 { return "\(seconds) 秒前" }
        return "\(seconds/60) 分钟前"
    }
    var body: some View {
        let snapshot = model.stream?.buffer?.snapshot()
        let rows = column.ordered(snapshot?.0 == true ? snapshot!.1 : model.ruleRows,query:query,ascending:ascending)
        GeometryReader { geo in
            let width = geo.size.width
            let app = width*0.19, rule = width*0.14
            VStack(spacing:0) {
                HStack(spacing:12) {
                    ForEach(Rejection.Column.allCases,id:\.self) { col in
                        Button {
                            ascending = column == col ? !ascending : (col != .latest && col != .count)
                            column = col
                        } label: {
                            let trailing = col == .count || col == .latest
                            let w: CGFloat? = col == .app ? app : col == .rule ? rule : col == .count ? 62 : col == .latest ? 102 : nil
                            Text(col.rawValue).face(12,.regular,Ink.weak)
                                .padding(.leading,col == .app ? 34 : 0)
                                .frame(width:w,height:34,alignment:trailing ? .trailing : .leading)
                                .frame(maxWidth:col == .target ? .infinity : nil,alignment:.leading).contentShape(Rectangle())
                        }.accessibilityLabel("按"+col.rawValue+"排序")
                    }
                }
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(rows) { row in
                            HStack(spacing:12) {
                                HStack(spacing:14) {
                                    if row.id.app.isEmpty { Flag(code:"",size:20) }
                                    else { AppIcon(name:row.name,path:model.traffic.icons[row.id.app],size:20) }
                                    Text(row.name).face(14,.semibold,Ink.main).help(row.name)
                                }.frame(width:app,alignment:.leading)
                                Text(row.id.target).face().frame(maxWidth:.infinity,alignment:.leading).help(row.id.target)
                                Text(row.id.rule).face().frame(width:rule,alignment:.leading).help(row.id.rule)
                                Text(String(row.count)).face(13,.regular,Ink.main).frame(width:62,alignment:.trailing)
                                Text(age(row.latest)).face(13,.regular,Ink.weak).frame(width:102,alignment:.trailing)
                            }.frame(height:40)
                        }
                        if rows.isEmpty { Text(query.isEmpty ? "没有拦截" : "没有结果").face().padding(30) }
                    }
                }.scrollIndicators(.never)
            }
        }.padding(.horizontal,12)
    }
}

struct Details: View {
    @ObservedObject var model: Monitor
    @State private var overApp = false
    @State private var query = ""
    @State private var column = Column.speed
    @State private var ascending = false

    var body: some View {
        let t = model.traffic
        let rows = column.ordered(model.detailTab == .recent ? t.closed : t.rows,query:query,ascending:ascending)
        VStack(spacing:0) {
            HStack(spacing:22) {
                ForEach(DetailTab.allCases,id:\.self) { tab in
                    let active = model.detailTab == tab
                    let count = tab == .active ? t.rows.count : tab == .recent ? t.closed.count : t.rejected
                    Button { model.detailTab = tab; model.expand(nil) } label: {
                        HStack(spacing:6) {
                            Text(tab.rawValue).face(14,active ? .semibold : .regular,active ? Ink.main : Ink.sub)
                            Text(count.map(String.init) ?? "—").face(13,.regular,Ink.weak)
                        }.frame(height:42).overlay(alignment:.bottom) {
                            if active { Rectangle().fill(Ink.purple).frame(height:2) }
                        }
                    }.help(tab == .blocked ? "明细从打开看板开始记录" : tab.rawValue)
                }
                Spacer()
                HStack(spacing:8) {
                    Image(systemName:"magnifyingglass")
                    TextField("搜索",text:$query).textFieldStyle(.plain)
                        .accessibilityLabel("搜索连接")
                }.face().padding(.horizontal,10).frame(width:230,height:30)
                    .background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:7))
            }.frame(height:42).overlay(alignment:.bottom) { Rectangle().fill(Ink.line).frame(height:1) }.padding(.horizontal,12).padding(.bottom,16)
            if model.detailTab == .blocked { RejectionList(model:model,query:query) }
            else {
            HStack(spacing:14) {
                ForEach(Column.allCases,id:\.self) { col in
                    Button {
                        ascending = column == col ? !ascending : [.target,.node,.app].contains(col)
                        column = col
                    } label: {
                        let active = column == col
                        Group {
                            if col == .app {
                                if active { Text(ascending ? "↑" : "↓") }
                                else { Image(systemName:"app").opacity(overApp ? 1 : 0) }
                            }
                            else { Text(col.rawValue+(active ? (ascending ? " ↑" : " ↓") : "")) }
                        }.face(12,.medium,active ? Ink.main : Ink.weak)
                            .frame(width:width(col),height:30,alignment:alignment(col))
                            .frame(maxWidth:col == .target ? .infinity : nil,alignment:.leading)
                            .contentShape(Rectangle())
                    }.onHover { inside in if col == .app { overApp = inside } }
                    .accessibilityLabel("按"+col.rawValue+"排序").help("按"+col.rawValue+"排序")
                }
            }.padding(.horizontal,12).frame(height:30)
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(rows) { row in
                        DetailRow(row:row,model:model)
                    }
                }
                if rows.isEmpty { Text(query.isEmpty ? "暂无连接" : "没有结果").face().padding(30) }
            }.scrollIndicators(.never)
            }
        }.padding(.horizontal,20).padding(.top,50).padding(.bottom,16)
    }
    func width(_ c: Column) -> CGFloat? {
        switch c {
        case .app: return 22
        case .target: return nil
        case .node: return 150
        case .speed: return 92
        case .total: return 78
        case .age: return 70
        }
    }
    func alignment(_ c: Column) -> Alignment {
        [.speed,.total,.age].contains(c) ? .trailing : .leading
    }
}

struct DetailRow: View {
    let row: Line
    @ObservedObject var model: Monitor
    var body: some View {
        let c = row.connection
        let expanded = model.expanded?.id == row.id
        VStack(spacing:0) {
            Button { model.expand(expanded ? nil : row) } label: {
                HStack(spacing:14) {
                    AppIcon(name:c.displayProcess,path:c.appPath)
                    HStack(spacing:8) {
                        Text(c.host).face(14,.semibold,Ink.main).help(c.target)
                        Text(c.displayProcess).face(12).frame(maxWidth:104,alignment:.leading)
                            .fixedSize(horizontal:true,vertical:false).help(c.displayProcess)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    HStack(spacing:9) {
                        Flag(code:model.evidence.region(c.node),size:16)
                        Text(ExitName.label(c.node,region:model.evidence.region(c.node))).face().help(c.node)
                    }.frame(width:150,alignment:.leading)
                    Text(volume(row.speed.total,speed:true)).face().frame(width:92,alignment:.trailing)
                    Text(volume(row.bytes)).face().frame(width:78,alignment:.trailing)
                    Text(duration(row.age)).face().frame(width:70,alignment:.trailing)
                }.padding(.horizontal,12).frame(height:42).contentShape(Rectangle())
            }.accessibilityHint(expanded ? "收起链路" : "展开链路并检测出口")
            if expanded {
                HStack(spacing:12) {
                    Text("规则 "+c.matched).help(c.matched)
                    if !c.groups.isEmpty { arrow; Text(c.groups).help(c.groups) }
                    arrow
                    Flag(code:model.evidence.region(c.node),size:16)
                    Text(ExitName.label(c.node,region:model.evidence.region(c.node))).help(c.node)
                    arrow
                    ExitLabel(results:[model.exit(host:c.host,node:c.node)],aligned:false)
                    Spacer(minLength:2)
                    let id = domain(c.host).map(Subject.host) ?? .app(c.process)
                    let added = model.contains(id)
                    Button(added ? "已关注" : "关注") { model.add(id) }
                        .disabled(added).padding(.horizontal,12).frame(height:28)
                        .background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:7)).fixedSize()
                        .help(model.traffic.title(id))
                }.face(13,.medium,Ink.main).padding(.leading,48).padding(.trailing,12).padding(.bottom,6).frame(height:46)
            }
        }.background(expanded ? .white.opacity(0.05) : .clear,in:RoundedRectangle(cornerRadius:9))
            .overlay(alignment:.top) { if !expanded { Rectangle().fill(.white.opacity(0.04)).frame(height:1) } }
    }
    var arrow: some View { Image(systemName:"arrow.right").foregroundColor(Ink.weak) }
    func duration(_ t: Double) -> String {
        if t < 60 { return "\(Int(t)) 秒" }
        if t < 3600 { return "\(Int(t/60)) 分" }
        return "\(Int(t/3600)) 小时"
    }
}

// Observe marked text as well as committed edits. SwiftUI's TextField binding
// only receives the latter for some input methods.
struct QueryInput: NSViewRepresentable {
    let model: Monitor
    final class Editor: NSTextView {
        weak var model: Monitor?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window, self.model?.page.isSearch == true else { return }
                window.makeFirstResponder(self)
                self.setSelectedRange(NSRange(location:self.string.utf16.count,length:0))
            }
        }
        func publish() {
            guard let model, model.page.isSearch, model.search != string else { return }
            model.cursor = 0
            model.search = string
        }
        override func didChangeText() { super.didChangeText(); publish() }
        override func setMarkedText(_ value: Any, selectedRange: NSRange, replacementRange: NSRange) {
            super.setMarkedText(value,selectedRange:selectedRange,replacementRange:replacementRange)
            publish()
        }
        override func unmarkText() { super.unmarkText(); publish() }
        override func insertNewline(_ sender: Any?) { model?.submit() }
        override func moveDown(_ sender: Any?) { model?.move(1) }
        override func moveUp(_ sender: Any?) { model?.move(-1) }
        override func cancelOperation(_ sender: Any?) { model?.escape() }
    }
    func makeNSView(context: Context) -> NSScrollView {
        let view = NSScrollView()
        view.drawsBackground = false
        let editor = Editor(frame:NSRect(x:0,y:0,width:200,height:20))
        editor.model = model
        editor.string = model.search
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.drawsBackground = false
        editor.font = .systemFont(ofSize:14)
        editor.textColor = NSColor(Ink.main)
        editor.insertionPointColor = NSColor(Ink.purple)
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = false
        editor.textContainer?.containerSize = NSSize(width:100000,height:20)
        editor.isHorizontallyResizable = true
        editor.isVerticallyResizable = false
        editor.setAccessibilityLabel(model.searchPrompt)
        view.documentView = editor
        return view
    }
    func updateNSView(_ view: NSScrollView,context: Context) {
        guard let editor = view.documentView as? Editor, !editor.hasMarkedText(),editor.string != model.search else { return }
        editor.string = model.search
    }
}
