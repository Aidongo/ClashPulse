import SwiftUI

enum Ink {
    static let mint = Color(red: 0.38, green: 0.95, blue: 0.80)
    static let blue = Color(red: 0.59, green: 0.74, blue: 1)
    static let sky = LinearGradient(colors: [Color(red:0.07,green:0.19,blue:0.23),
        Color(red:0.06,green:0.10,blue:0.17),Color(red:0.12,green:0.14,blue:0.24)],
        startPoint:.topLeading,endPoint:.bottomTrailing)
}

struct Card: View {
    let summary: Summary?
    let preview: Bool
    let direct: Int
    var small = false
    private var status: String {
        if preview { return "示例" }
        return summary?.count == nil ? "未连接" : "快照"
    }
    private func speed(_ down: Bool) -> some View {
        let color = down ? Ink.mint : Ink.blue
        return HStack(spacing: 5) {
            Image(systemName: down ? "arrow.down.circle.fill" : "arrow.up.circle.fill").foregroundStyle(color)
            Text(summary?.rate.map { volume(down ? $0.down : $0.up, speed:true) } ?? "—")
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.72)
        }.font(.system(size:small ? 13 : 16,weight:.semibold,design:.rounded))
        .frame(maxWidth:.infinity,alignment:.leading)
        .accessibilityLabel((down ? "下载 " : "上传 ") + (summary?.rate.map { volume(down ? $0.down : $0.up, speed:true) } ?? "待采样"))
    }
    var body: some View {
        VStack(alignment:.leading,spacing:small ? 4 : 8) {
            HStack(spacing:5) {
                Image(systemName:"waveform.path.ecg").foregroundStyle(Ink.mint)
                Text(small ? "Clash" : "Clash Pulse").fontWeight(.semibold)
                Spacer(minLength:2)
                Circle().fill(summary?.count == nil ? Color.orange : Ink.blue).frame(width:6,height:6)
                Text(status).font(.system(size:11, weight:.medium)).opacity(0.86)
                if !small, let date = summary?.date {
                    Text(date,style:.time).font(.caption.monospacedDigit()).opacity(0.75)
                    if !preview { Text("·").opacity(0.6); Text(date,style:.relative).font(.caption).opacity(0.75) }
                }

            }.font(.system(size:small ? 13 : 15,design:.rounded)).lineLimit(1).minimumScaleFactor(0.75)
            HStack(alignment:.center,spacing:12) {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(summary?.count.map(String.init) ?? "—")
                        .font(.system(size:small ? 31 : 42,weight:.bold,design:.rounded)).monospacedDigit()
                    Text(summary?.count == nil ? "等待连接" : "活跃连接").font(.system(size:11,weight:.medium)).opacity(0.76)
                }.lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
                if !small {
                    Spacer()
                    if let total = summary?.count {
                        VStack(alignment:.trailing,spacing:3) {
                            Text("直连  \(direct)").foregroundStyle(Ink.mint)
                            Text("其他  \(total-direct)").foregroundStyle(Ink.blue)
                        }.font(.caption.monospacedDigit())
                    }
                }
            }.frame(maxHeight:.infinity)
            if small {
                speed(true)
                speed(false)
                if let date = summary?.date {
                    Text(date,style:.relative).font(.system(size:10)).opacity(0.75)
                }
            } else {
                Rectangle().fill(.white.opacity(0.13)).frame(height:1)
                HStack(spacing:12) { speed(true); speed(false) }
            }
        }.foregroundStyle(.white).padding(small ? 13 : 17)
    }
}
