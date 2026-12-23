import SwiftUI

struct Activity {
    struct Group { let name: String; let count: Int }
    let summary: Summary
    let direct: Int
    let apps: [Group]
    let tcp: Int
    let udp: Int
    var total: Int { summary.count ?? 0 }
    var offline: Bool { summary.count == nil }
    static var unavailable: Activity { Activity(summary:.blank,direct:0,apps:[],tcp:0,udp:0) }
    static var demo: Activity {
        Activity(summary: Summary(date:Date(), count:42,rate:Pair(down:3262000,up:177000),history:[]),
            direct:13,apps:[Group(name:"Safari",count:18),Group(name:"Mail",count:12),Group(name:"Music",count:7)],tcp:39,udp:3)
    }
}

struct Dashboard: View {
    let data: Activity
    var preview = false
    private var portion: Double { Double(data.direct) / Double(max(1,data.total)) }

    func speed(_ down: Bool) -> some View {
        let tint = down ? Ink.mint : Ink.blue
        return VStack(alignment:.leading,spacing:5) {
            Label(down ? "下载" : "上传",systemImage:down ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .font(.system(size:12,weight:.medium)).foregroundStyle(tint)
            Text(data.summary.rate.map { volume(down ? $0.down : $0.up,speed:true) } ?? "—")
                .font(.system(size:19,weight:.semibold,design:.rounded)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.vertical,9)
            .background(.white.opacity(0.075),in:RoundedRectangle(cornerRadius:13))
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:6) {
                Image(systemName:"waveform.path.ecg").foregroundStyle(Ink.mint)
                Text("Clash Pulse").font(.system(size:16,weight:.semibold,design:.rounded))
                Spacer()
                if preview { Text("示例") }
                else {
                    Text(data.offline ? "未连接" : "快照")
                    Text(data.summary.date,style:.time).monospacedDigit()
                }
            }.font(.caption)
            Spacer(minLength:6)
            HStack(spacing:14) {
                ZStack {
                    Circle().stroke(data.total == 0 ? .white.opacity(0.15) : Ink.blue,lineWidth:7)
                    Circle().trim(from:0,to:portion).stroke(Ink.mint,lineWidth:7).rotationEffect(.degrees(-90))
                    Image(systemName:"point.3.connected.trianglepath.dotted").font(.title3)
                }.frame(width:49,height:49).padding(4)
                VStack(alignment:.leading,spacing:1) {
                    Text(data.offline ? "—" : String(data.total)).font(.system(size:36,weight:.bold,design:.rounded))
                    Text("活跃连接").font(.caption).opacity(0.8)
                }
                Spacer(minLength:2)
                VStack(alignment:.leading,spacing:6) {
                    key("直连",data.direct,Ink.mint)
                    key("其他",data.total-data.direct,Ink.blue)
                }.frame(maxWidth:95)
            }
            Spacer(minLength:6)
            HStack(spacing:10) { speed(true); speed(false) }
            Spacer(minLength:7)
            if data.offline {
                Label("请检查 Clash Verge 内核",systemImage:"wifi.slash").foregroundStyle(.orange)
                Text("点按查看连接状态").font(.caption).opacity(0.75).padding(.top,6)
            } else {
                HStack {
                    Text("按进程统计").fontWeight(.semibold)
                    Spacer()
                    Text("TCP \(data.tcp)  ·  UDP \(data.udp)").monospacedDigit().opacity(0.7)
                }.font(.caption)
                if data.apps.isEmpty { Text("暂无活跃连接").font(.callout).padding(.top,10) }
                ForEach(data.apps.indices,id:\.self) { i in
                    let app = data.apps[i]
                    HStack(spacing:10) {
                        Text(app.name).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading).privacySensitive()
                        GeometryReader { geo in
                            ZStack(alignment:.leading) {
                                Capsule().fill(.white.opacity(0.1))
                                Capsule().fill(Ink.mint).frame(width:geo.size.width*Double(app.count)/Double(max(1,data.total)))
                            }
                        }.frame(width:90,height:5)
                        Text(String(app.count)).monospacedDigit().frame(width:32,alignment:.trailing)
                    }.font(.system(size:12,weight:.medium)).padding(.top,6)
                }
            }
            Spacer(minLength:5)
            HStack {
                if !preview {
                    Text(data.summary.date,style:.relative)
                    Text("前采样")
                }
                Spacer()
                Text("查看连接").foregroundStyle(Ink.mint)
                Image(systemName:"chevron.right").foregroundStyle(Ink.mint)
            }.font(.system(size:11)).opacity(0.88)
        }.foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75).padding(17)
    }
    func key(_ label:String,_ count:Int,_ color:Color) -> some View {
        HStack(spacing:6) {
            Circle().fill(color).frame(width:7,height:7)
            Text(label).opacity(0.82)
            Spacer(minLength:2)
            Text(data.offline ? "—" : String(count)).fontWeight(.semibold).monospacedDigit()
        }.font(.system(size:13))
    }
}
