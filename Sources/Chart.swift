import SwiftUI

struct Layout {
    static let minimum = CGSize(width:720,height:640)
    var width, height: Double
    init(width: Double,height: Double) {
        self.width = max(Self.minimum.width,width)
        self.height = max(Self.minimum.height,height)
    }
    var split: Double { height-min(280,max(224,height*248/740)) }
    var base: Double { split-68 }
    var top: Double { 196 }
    var right: Double { width-32 }
    var span: Double { right-32 }
    var compact: Bool { width < 960 }
    var column: Double { 164 }
    var blocked: Double { compact ? 34 : 84 }
    var slots: Int { min(4,max(1,Int((span-blocked-(compact ? 206 : 272))/(column+gap(0)))-1)) }
    func gap(_ count:Int) -> Double { compact ? 14 : 24 }
    func rowWidth(_ count:Int) -> Double { Double(count-1)*(column+gap(count))+blocked }
    func countWidth(_ count:Int) -> Double { blocked }
    func marker(_ x:Double) -> Double { max(120,min(right-19,x)) }

}

struct Chart: View {
    let layout: Layout
    let traffic: Traffic
    let focus: Focus?
    let selectedTime: Double?
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var points: [Point] { traffic.history.points }
    private var span: Double { layout.span }
    private var active: Bool { traffic.online }
    private func x(_ point: Point) -> Double { layout.right-(traffic.now-point.time)*span/300 }
    private func y(_ speed: Double) -> Double {
        layout.base-speed/traffic.history.ceiling*(layout.base-layout.top)
    }
    static func nearest(time: Double,in points: [Point]) -> Double? {
        guard let point = points.min(by:{ abs($0.time-time) < abs($1.time-time) }),
              abs(point.time-time) <= 2.5 else { return nil }
        return point.time
    }
    var body: some View {
        let selected = selectedTime.flatMap { time in points.firstIndex { $0.time == time } }
        ZStack(alignment:.topLeading) {
            Canvas { ctx,_ in draw(&ctx,selected:selected) }.allowsHitTesting(false)
            if active && focus == nil {
                ForEach(traffic.history.peaks(width:span),id:\.self) { i in
                    if let leader = points[i].leaders.first {
                        let path = traffic.icons[leader.app]
                        let px = x(points[i])
                        AppIcon(name:traffic.displayName(leader.app),path:path,size:20)
                            .position(x:px,y:y(points[i].total.down)-19)
                            .opacity(selected.map { i > $0 ? 0.3 : 1 } ?? 1)
                    }
                }
            }
            if let i = selected, !points[i].leaders.isEmpty {
                let p = points[i]
                let px = x(p), py = y(p.value(focus).down)
                tooltip(p)
                    .position(x:px+195 < layout.width ? px+105 : px-105,
                              y:min(layout.base-36,max(layout.top+30,py+42)))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(width:layout.width,height:layout.split)
        .contentShape(Rectangle())
        .animation(Motion.transition(reduced:reduce),value:selected != nil)
    }

    func tooltip(_ p: Point) -> some View {
        VStack(spacing:0) {
            ForEach(p.leaders,id:\.app) { leader in
                HStack(spacing:8) {
                    AppIcon(name:traffic.displayName(leader.app),path:traffic.icons[leader.app],size:18)
                    Text(traffic.displayName(leader.app)).face(13,.medium,Ink.main)
                    Spacer(minLength:2)
                    Text(volume(leader.speed,speed:true)).face().fixedSize()
                }.frame(height:26)
            }
        }.padding(.horizontal,12).padding(.vertical,7).frame(width:178).panel()
    }

    private func draw(_ ctx: inout GraphicsContext, selected: Int?) {
        let base = layout.base, top = layout.top, right = layout.right
        func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, dashed: Bool = false) {
            var p = Path()
            p.move(to:a); p.addLine(to:b)
            ctx.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:1,dash:dashed ? [2,4] : []))
        }
        func label(_ s: String, _ x: Double, _ y: Double, _ anchor: UnitPoint = .leading) {
            let t = Text(s).font(.system(size:11.5,weight:.medium)).monospacedDigit().foregroundColor(Ink.axis)
            ctx.draw(t,at:CGPoint(x:x,y:y),anchor:anchor)
        }
        func dot(_ at: CGPoint, offline: Bool = false) {
            let r = offline ? 4.0 : 5.0
            let p = Path(ellipseIn:CGRect(x:at.x-r,y:at.y-r,width:r*2,height:r*2))
            ctx.fill(p,with:.color(offline ? Ink.bg : .white))
            if offline { ctx.stroke(p,with:.color(Ink.local),lineWidth:2) }
        }
        guard active || !points.isEmpty else { return }
        for i in 0...2 {
            let v = traffic.history.ceiling*Double(i)/2
            let py = y(v)
            line(CGPoint(x:32,y:py),CGPoint(x:right,y:py),.white.opacity(i == 0 ? 0.12 : 0.07))
            if i == 2 { label(volume(v,speed:true).replacingOccurrences(of:".0 ",with:" "),32,py-10) }
        }
        label("5 分钟前",32,base+18)
        label("现在",right,base+18,.trailing)
        guard !points.isEmpty else { return }

        func curve(_ color: Color, _ width: Double, fill: Bool = false, fillTop: Double? = nil, _ value: (Point)->Double) {
            var path = Path(), area = Path()
            var first = 0.0
            for i in points.indices {
                let p = points[i]
                let xy = CGPoint(x:x(p),y:y(value(p)))
                if i == 0 || p.segment != points[i-1].segment {
                    path.move(to:xy); area.move(to:xy); first = xy.x
                } else {
                    path.addLine(to:xy); area.addLine(to:xy)
                }
                if i == points.count-1 || p.segment != points[i+1].segment {
                    area.addLine(to:CGPoint(x:xy.x,y:base))
                    area.addLine(to:CGPoint(x:first,y:base))
                    area.closeSubpath()
                }
            }
            let origin = fillTop ?? top
            if fill && origin < base {
                ctx.fill(area,with:.linearGradient(Gradient(colors:[color.opacity(color == Ink.alert ? 0.5 : 0.4),color.opacity(color == Ink.alert ? 0.04 : 0.02)]),
                    startPoint:CGPoint(x:0,y:origin),endPoint:CGPoint(x:0,y:base)))
            }
            ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:width,lineJoin:.round))
        }
        if !active {
            curve(Color(hex:0x4A4E56),2.25) { $0.total.down }
            let p = points.last!
            let at = CGPoint(x:x(p),y:y(p.total.down))
            line(at,CGPoint(x:at.x,y:base),.white.opacity(0.2),dashed:true)
            dot(at,offline:true)
            return
        }
        if focus != nil { curve(Color(hex:0x3E4148),1.75) { $0.total.down } }
        else { curve(Ink.upload,1.75) { $0.total.up } }
        let tint: Color = focus == .nodes([direct]) ? Ink.local : Ink.purple
        let originalPlot = ctx
        if case .item(let id) = focus {
            var regions = Path()
            var start:Double?
            for p in points {
                if p.wrong.contains(id) && start == nil { start = x(p) }
                if !p.wrong.contains(id), let from = start {
                    regions.addRect(CGRect(x:from,y:top-2,width:x(p)-from,height:base-top+4))
                    start = nil
                }
            }
            if let start { regions.addRect(CGRect(x:start,y:top-2,width:max(0,right+2-start),height:base-top+4)) }
            ctx.clip(to:regions,options:.inverse)
        }
        curve(tint,2.25,fill:true) { $0.value(focus).down }
        ctx = originalPlot
        if case .item(let id) = focus {
            let original = ctx
            var marked = false
            var i = 0
            while i < points.count {
                guard points[i].wrong.contains(id) else { i += 1; continue }
                let first = i
                var peak = 0.0
                while i < points.count, points[i].segment == points[first].segment, points[i].wrong.contains(id) {
                    peak = max(peak,points[i].value(focus).down)
                    i += 1
                }
                let begin = x(points[first]), end = i < points.count ? x(points[i]) : right
                ctx = original
                ctx.clip(to:Path(CGRect(x:begin,y:top-2,width:max(0,end-begin),height:base-top+4)))
                let origin = peak > 0 ? max(top,y(peak)) : base
                curve(Ink.alert,2.25,fill:true,fillTop:origin) { $0.value(focus).down }
                ctx = original
                if !marked {
                    marked = true
                    line(CGPoint(x:begin,y:top),CGPoint(x:begin,y:base),Ink.alert.opacity(0.6),dashed:true)
                    let stamp = (points[first].incidentStarts[id] ?? points[first].date).map(clockLabel) ?? ""
                    ctx.draw(Text(stamp).font(.system(size:12,weight:.medium)).foregroundColor(Ink.alert),
                             at:CGPoint(x:layout.marker(begin),y:top-14),anchor:.center)
                }
            }
        }
        if let selected {
            let point = points[selected]
            let at = CGPoint(x:x(point),y:y(point.value(focus).down))
            let mask = CGRect(x:at.x,y:top-32,width:max(0,right-at.x+2),height:base-top+32)
            ctx.fill(Path(mask),with:.color(Ink.bg.opacity(0.72)))
            line(CGPoint(x:at.x,y:at.y-10),CGPoint(x:at.x,y:base),.white.opacity(0.35))
            dot(at)
        } else if let current = traffic.current {
            dot(CGPoint(x:x(current),y:y(current.value(focus).down)))
        }
    }
}
