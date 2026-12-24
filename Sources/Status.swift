import AppKit
import SwiftUI

@MainActor enum StatusIcon {
    static func image(wrong: Bool, appearance: NSAppearance) -> NSImage? {
        let dark = wrong && appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        let renderer = ImageRenderer(content:PulseMark(wrong:wrong)
            .frame(width:20,height:20).foregroundStyle(dark ? Color.white : Color.black)
            .environment(\.colorScheme,dark ? .dark : .light))
        renderer.scale = 2
        let image = renderer.nsImage
        image?.isTemplate = !wrong
        return image
    }
}

struct PulseMark: View {
    var wrong = false
    var offline = false
    var body: some View {
        Canvas { context,size in
            let sx = size.width/900, sy = size.height/900
            var path = Path()
            path.move(to:CGPoint(x:60*sx,y:676*sy))
            path.addLine(to:CGPoint(x:196*sx,y:676*sy))
            path.addQuadCurve(to:CGPoint(x:218*sx,y:658*sy),control:CGPoint(x:214*sx,y:676*sy))
            path.addLine(to:CGPoint(x:282*sx,y:350*sy))
            path.addQuadCurve(to:CGPoint(x:324*sx,y:336*sy),control:CGPoint(x:292*sx,y:308*sy))
            path.addLine(to:CGPoint(x:408*sx,y:420*sy))
            path.addQuadCurve(to:CGPoint(x:440*sx,y:432*sy),control:CGPoint(x:422*sx,y:432*sy))
            path.addLine(to:CGPoint(x:584*sx,y:432*sy))
            path.addQuadCurve(to:CGPoint(x:616*sx,y:420*sy),control:CGPoint(x:602*sx,y:432*sy))
            path.addLine(to:CGPoint(x:700*sx,y:336*sy))
            path.addQuadCurve(to:CGPoint(x:742*sx,y:350*sy),control:CGPoint(x:732*sx,y:308*sy))
            path.addLine(to:CGPoint(x:784*sx,y:590*sy))
            context.stroke(path,with:.foreground,style:StrokeStyle(lineWidth:84*sx,lineCap:.round,lineJoin:.round))
            context.fill(Path(ellipseIn:CGRect(x:692*sx,y:574*sy,width:196*sx,height:196*sy)),with:wrong ? .color(Ink.alert) : .foreground)
        }.opacity(offline ? 0.35 : 1).accessibilityLabel(offline ? "无法监测" : wrong ? "走错出口" : "Clash Pulse")
    }
}

struct PulsePanel: View {
    @ObservedObject var model: Monitor
    @ObservedObject var system: SystemServices
    let open: () -> Void
    let quit: () -> Void
    var hint = false
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            if hint { Text("仍在这里监测").face(12,.medium,Ink.main).padding(.bottom,12) }
            HStack(alignment:.firstTextBaseline,spacing:14) {
                if model.traffic.online {
                    Speed(down:model.rate.down,size:28)
                    Text("↑ "+volume(model.rate.up,speed:true)).face(13)
                } else { Text("未连接").face(26,.semibold,Ink.main) }
            }.padding(.bottom,10)
            Today(day:model.day).padding(.bottom,14)
            Rectangle().fill(Ink.line).frame(height:1)
            let names = ExitName.labels(model.routing.results.values.flatMap { $0.actual })
            ForEach(model.watches.filter { $0.expected != nil }) { watch in
                Button {
                    model.navigate(.item(watch.id)); open()
                } label: {
                    HStack(spacing:10) {
                        SubjectIcon(model:model,id:watch.id,group:watch.isGroup)
                        Text(watch.isGroup ? watch.title : model.traffic.title(watch.id)).face(14,.semibold,Ink.main)
                        Spacer(minLength:0)
                        if let result = model.routing.results[watch.id], result.status == .missing {
                            Text("已失效").face(13,.regular,Ink.alert)
                        } else if let result = model.routing.results[watch.id], let actual = result.highlighted.first ?? result.actual.first {
                            Flag(code:actual.region,size:16)
                            Text(names[actual.node] ?? ExitName.label(actual.node,region:actual.region)).face(13,.medium,result.alert ? Ink.alert : Ink.main).help(actual.node)
                        } else { Text("不确定").face(12) }
                    }.frame(height:52).contentShape(Rectangle())
                        .background {
                            if model.routing.results[watch.id]?.alert == true {
                                RoundedRectangle(cornerRadius:8).fill(Ink.warningRow)
                                    .padding(.horizontal,-8).padding(.vertical,4)
                            }
                        }
                }
            }
            Rectangle().fill(Ink.line).frame(height:1).padding(.bottom,6)
            Button("打开看板",action:open).face(13,.medium,Ink.main).frame(height:30)
            Toggle("开机自动启动",isOn:Binding(get:{system.loginEnabled},set:{system.setLogin($0)}))
                .toggleStyle(PulseToggle()).face(13,.regular,Ink.main).frame(height:30)
            if system.loginNeedsApproval { Text("请在系统设置中允许开机启动").face(10) }
            if system.loginFailed { Text("开机启动未能更新").face(10) }
            Button(action:quit) {
                HStack { Text("退出，不再提醒"); Spacer(); Text("⌘Q").foregroundStyle(Ink.weak) }.face(13,.regular,Ink.main)
            }.frame(height:30)
        }.padding(18).frame(width:320).background(Color(hex:0x16181C)).buttonStyle(.plain).preferredColorScheme(.dark)
    }
}
