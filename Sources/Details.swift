import SwiftUI

struct Details: View {
    @ObservedObject var model: Monitor
    @State private var query = ""
    @State private var scope = 0
    @State private var order = 0
    @State private var expanded: String?
    private var filtered: [Connection] {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        return model.rows.filter {
            (scope == 0 || (scope == 1 && $0.direct) || (scope == 2 && !$0.direct && $0.chains?.first != nil)) && $0.matches(q)
        }.sorted { a,b in
            switch order {
            case 1: return a.download > b.download
            case 2: return a.upload > b.upload
            default: return (a.start ?? "") > (b.start ?? "")
            }
        }
    }
    var body: some View {
        let rows = filtered
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:16) {
                Image(systemName:"waveform.path.ecg").font(.title2).foregroundStyle(.teal)
                Text("活跃连接").font(.title2.bold())
                Text(model.summary?.count.map(String.init) ?? "—").font(.title2.monospacedDigit())
                Spacer()
                if let r = model.summary?.rate {
                    Label(volume(r.down,speed:true),systemImage:"arrow.down.circle.fill").foregroundStyle(.teal)
                    Label(volume(r.up,speed:true),systemImage:"arrow.up.circle.fill").foregroundStyle(.blue)
                }
                Button { model.poll() } label: { Image(systemName:"arrow.clockwise") }.help("立即刷新")
            }.font(.body.monospacedDigit()).padding(18)
            HStack(spacing:12) {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索目标、进程、节点或规则",text:$query).textFieldStyle(.plain)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain) }
                }.padding(7).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:8))
                Picker("范围",selection:$scope) {
                    Text("全部").tag(0); Text("直连").tag(1); Text("其他节点").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:200)
                Picker("排序",selection:$order) {
                    Text("最近建立").tag(0); Text("下载最多").tag(1); Text("上传最多").tag(2)
                }.labelsHidden().frame(width:110)
            }.padding(.horizontal,18).padding(.bottom,12)
            HStack(spacing:14) {
                Text("目标 / 进程").frame(maxWidth:.infinity,alignment:.leading)
                Text("实际节点 / 规则").frame(width:195,alignment:.leading)
                Text("累计下载").frame(width:87,alignment:.trailing)
                Text("累计上传").frame(width:87,alignment:.trailing)
            }.font(.caption).foregroundStyle(.secondary).padding(.vertical,7).padding(.horizontal,24)
            Divider()
            if let error = model.error {
                ContentUnavailableView("连接不可用",systemImage:"wifi.slash",description:Text(error + " 每 2 秒自动重试。"))
            } else if rows.isEmpty {
                ContentUnavailableView(model.rows.isEmpty ? "暂无活跃连接" : "没有匹配的连接",systemImage:"network")
            } else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(rows) { row in
                            connectionRow(row)
                            Divider().padding(.leading,24)
                        }
                    }
                }.background(Color(nsColor:.textBackgroundColor))
            }
            Divider()
            HStack {
                Text("显示 \(rows.count) 条 · 点击连接查看完整链路")
                Spacer()
                if let s = model.summary { Text("每 2 秒采样 · " + s.date.formatted(date:.omitted,time:.standard)).monospacedDigit() }
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,18).padding(.vertical,10)
        }.frame(minWidth:760,minHeight:420)
    }

    @ViewBuilder private func connectionRow(_ row: Connection) -> some View {
        let open = expanded == row.id
        VStack(alignment:.leading,spacing:8) {
            Button { expanded = open ? nil : row.id } label: {
                HStack(spacing:14) {
                    HStack(spacing:9) {
                        Image(systemName:open ? "chevron.down" : "chevron.right").frame(width:10).font(.caption2).foregroundStyle(.secondary)
                        VStack(alignment:.leading,spacing:4) {
                            Text(row.target).fontWeight(.medium).truncationMode(.middle)
                            Text(row.process + " · " + (row.metadata.network ?? "").uppercased()).font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    VStack(alignment:.leading,spacing:4) {
                        Text(row.direct ? "DIRECT · 直连" : row.node).foregroundStyle(row.direct ? Color.secondary : Color.teal)
                        Text(row.rule ?? "—").font(.caption).foregroundStyle(.secondary)
                    }.frame(width:195,alignment:.leading)
                    Text(volume(row.download)).frame(width:87,alignment:.trailing)
                    Text(volume(row.upload)).frame(width:87,alignment:.trailing)
                }.monospacedDigit().lineLimit(1).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if open {
                VStack(alignment:.leading,spacing:5) {
                    Text("目标　" + row.target)
                    Text("进程　" + row.process)
                    Text("链路　" + (row.path.isEmpty ? "未报告" : row.path))
                    Text("规则　" + (row.rule ?? "—"))
                }.textSelection(.enabled).font(.callout).padding(.leading,19)
            }
        }.padding(.horizontal,24).padding(.vertical,10).background(open ? Color.accentColor.opacity(0.06) : .clear)
    }
}
