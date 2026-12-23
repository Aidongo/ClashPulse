import SwiftUI

struct Details: View {
    @ObservedObject var model: Monitor
    @State private var overApp = false
    @State private var recent = false
    @State private var query = ""
    @State private var column = Column.speed
    @State private var ascending = false

    var body: some View {
        let t = model.traffic
        let rows = column.ordered(recent ? t.closed : t.rows,query:query,ascending:ascending)
        VStack(spacing:0) {
            HStack(spacing:22) {
                Button { recent = false; model.expand(nil) } label: {
                    HStack(spacing:5) {
                        Text("进行中").face(20,.semibold,recent ? Ink.weak : Ink.main)
                        Text(t.online ? "\(t.rows.count)" : "未连接").face(12).offset(y:-4)
                    }
                }
                Button("最近关闭") { recent = true; model.expand(nil) }
                    .face(20,.semibold,recent ? Ink.main : Ink.weak)
                Spacer()
                HStack(spacing:8) {
                    Image(systemName:"magnifyingglass")
                    TextField("域名、应用、节点、规则",text:$query).textFieldStyle(.plain)
                        .accessibilityLabel("搜索连接")
                }.face().padding(.horizontal,10).frame(width:230,height:30)
                    .background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:7))
            }.frame(height:34).padding(.horizontal,12).padding(.bottom,16)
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
                if rows.isEmpty { Text(query.isEmpty ? "暂无连接" : "没有匹配的连接").face().padding(30) }
            }.scrollIndicators(.never)
        }.padding(.horizontal,20).padding(.top,60).padding(.bottom,16)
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
                        Text(Region.label(c.node)).face().help(c.node)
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
                    Text(Region.label(c.node)).help(c.node)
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

struct AddWatch: View {
    @ObservedObject var model: Monitor
    var body: some View {
        let items = model.candidates
        VStack(spacing:0) {
            HStack(spacing:9) {
                Image(systemName:"magnifyingglass").foregroundColor(Ink.sub)
                ZStack(alignment:.leading) {
                    if model.search.isEmpty { Text("添加域名或应用").face(14) }
                    QueryInput(model:model).frame(height:20)
                }
            }.padding(.horizontal,16).frame(height:42)
            Rectangle().fill(Ink.line).frame(height:1)
            Button { model.newGroup() } label: {
                HStack(spacing:8) { GroupGlyph().frame(width:18,height:18); Text("新建组") }.face(13.5,.medium,Ink.main)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).frame(height:32)
            }.accessibilityLabel("新建组")
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(Array(items.enumerated()),id:\.element.id) { i,item in
                            let added = model.contains(item.id)
                            let title = model.traffic.title(item.id)
                            Button { model.add(item.id) } label: {
                                HStack(spacing:10) {
                                    if item.id.host != nil { Flag(code:"") }
                                    else { AppIcon(name:title,path:model.traffic.icons[item.id.name],size:18) }
                                    Text(title).face(13.5,.medium,Ink.main).help(title)
                                    Spacer()
                                    if let node = item.node { Flag(code:model.evidence.region(node)) }
                                    if added { Text("已关注").face(12) }
                                    else if model.cursor == i { Image(systemName:"return").face(11) }
                                }.padding(.horizontal,10).frame(height:36)
                                    .background(model.cursor == i ? Ink.line : .clear,in:RoundedRectangle(cornerRadius:7))
                                    .contentShape(Rectangle())
                            }.disabled(added)
                        }
                    }
                    .id(model.search)
                    if items.isEmpty { Text("没有匹配").face().padding(.top,12) }
                }.frame(height:144).scrollIndicators(.never)
                    .onChange(of:model.cursor) {
                        if items.indices.contains(model.cursor) { proxy.scrollTo(items[model.cursor].id) }
                    }
            }.padding(6)
        }.frame(width:316).panel(11)
    }
}

// Observe marked text as well as committed edits. SwiftUI's TextField binding
// only receives the latter for some input methods.
private struct QueryInput: NSViewRepresentable {
    let model: Monitor
    final class Editor: NSTextView {
        weak var model: Monitor?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.makeFirstResponder(self)
                self.setSelectedRange(NSRange(location:self.string.utf16.count,length:0))
            }
        }
        func publish() {
            guard let model, model.search != string else { return }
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
        editor.setAccessibilityLabel("添加域名或应用")
        view.documentView = editor
        return view
    }
    func updateNSView(_ view: NSScrollView,context: Context) {}
}
