import SwiftUI

struct Card: View {
    let data:Activity
    var mono = false
    var preview = false
    var placeholder = false
    var now = Date()
    private var compact:Bool { data.items.count > 3 }
    private var caption:String {
        if data.offline { return "未连接" }
        if !preview && now.timeIntervalSince(data.date) > 3600 { return "1 小时前更新" }
        return data.day.complete ? "今天" : clockLabel(data.day.first)+" 起"
    }
    var body:some View {
        if placeholder { WidgetPlaceholder() }
        else if data.items.isEmpty {
            linked(.add) {
                Text("添加关注").face(16,.semibold,Ink.main).frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
            }
        } else {
            GeometryReader { geo in
                let rowHeight = min(74,(geo.size.height-122)/3)/(compact ? 2 : 1)
                VStack(spacing:0) {
                    ForEach(data.items.prefix(6)) { item in
                        linked(.watch(item.id)) { row(item,height:rowHeight) }
                    }
                    Spacer(minLength:0)
                    Rectangle().fill(.white.opacity(0.14)).frame(height:0.5).padding(.horizontal,18)
                    HStack(alignment:.firstTextBaseline,spacing:3) {
                        Text(caption).face()
                        Spacer()
                        let pair = units(data.day.total)
                        Text(pair.0).face(16,.semibold,Ink.main)
                        Text(pair.1).face(13,.medium,Ink.sub)
                    }.padding(.horizontal,18).frame(height:37)
                    RollingChart(day:data.day,mono:mono,offline:data.offline)
                        .frame(height:50).padding(.horizontal,18).padding(.bottom,18)
                }.padding(.top,compact ? 13 : 5).frame(width:geo.size.width,height:geo.size.height,alignment:.top)
            }
        }
    }
    @ViewBuilder func linked<V:View>(_ destination:Destination,@ViewBuilder label:()->V) -> some View {
        #if WIDGET
        Link(destination:destination.url,label:label).buttonStyle(.plain)
        #else
        label()
        #endif
    }
    private func subtitle(_ item:Activity.Item) -> String {
        if item.missing { return "已失效" }
        let code = item.codes.first ?? ""
        if code == direct { return "直连" }
        let country = Region.name(code)
        if data.showIP,let ip = item.ip {
            return compact || country.isEmpty ? ip : country+"  "+ip
        }
        return country.nonempty ?? "不确定"
    }
    @ViewBuilder private func badge(_ code:String,size:CGFloat) -> some View {
        if mono && Region.valid.contains(code) {
            Text(code).face(max(11,size*0.47),.bold,.white).frame(width:size,height:size)
        } else { Flag(code:code,size:size) }
    }
    private func row(_ item:Activity.Item,height:CGFloat) -> some View {
        let dim = item.inactive && !item.wrong && !item.missing
        let size:CGFloat = compact ? 24 : 44
        let name = Text(item.name).face(compact ? 14 : 16,mono && item.wrong ? .heavy : .semibold,Ink.main)
        let sub = Text(subtitle(item)).face(13,mono && item.wrong ? .bold : .regular,
            mono ? .white : item.wrong || item.missing ? Ink.alert : Ink.sub)
            .truncationMode(.middle).minimumScaleFactor(11.0/13).opacity(dim ? 0.48 : 1)
        let box = RoundedRectangle(cornerRadius:compact ? 9 : 16)
        return HStack(spacing:compact ? 10 : 14) {
            if item.application { AppIcon(name:item.app ?? item.name,path:item.icon,size:size,monochrome:mono) }
            else if item.group { GroupGlyph().foregroundStyle(Ink.sub).frame(width:size,height:size) }
            else { Flag(code:"",size:size) }
            if compact {
                name.layoutPriority(1)
                Spacer(minLength:0)
                if subtitle(item).contains(":") {
                    sub.frame(minWidth:80,alignment:.trailing)
                } else {
                    sub.fixedSize(horizontal:true,vertical:false)
                }
            }
            else {
                VStack(alignment:.leading,spacing:3) { name; sub }.frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack(spacing:compact ? 4 : 9) {
                if item.wrong,let previous = item.previous {
                    badge(previous,size:compact ? 15 : 20).opacity(0.4)
                    Image(systemName:"chevron.right").face(11,.bold,mono ? .white : Ink.alert)
                }
                badge(item.codes.first ?? "",size:compact ? 20 : 34)
            }.fixedSize().opacity(dim ? 0.48 : 1)
        }.padding(.horizontal,10).frame(height:height-(compact ? 2 : 6))
            .background(box.fill(item.wrong && !mono ? Ink.warningRow : .clear))
            .overlay(box.strokeBorder(item.wrong && mono ? .white : .clear,lineWidth:2))
            .padding(.horizontal,8).frame(height:height).contentShape(Rectangle())
            .opacity(data.offline ? 0.45 : 1)
            .accessibilityElement(children:.combine).accessibilityHint(item.wrong ? "走错出口" : "查看关注")
    }
}

struct WidgetPlaceholder:View {
    var body:some View {
        VStack(spacing:0) {
            ForEach(0..<3,id:\.self) { _ in
                HStack(spacing:14) {
                    RoundedRectangle(cornerRadius:10).frame(width:44,height:44)
                    VStack(alignment:.leading,spacing:8) {
                        Capsule().frame(width:86,height:12)
                        Capsule().frame(width:124,height:9)
                    }
                    Spacer()
                    Circle().frame(width:34,height:34)
                }.frame(height:74)
            }
            Spacer(minLength:0)
            RoundedRectangle(cornerRadius:10).frame(height:68)
        }.padding(.horizontal,18).padding(.top,5).padding(.bottom,18)
            .foregroundStyle(.white.opacity(0.12)).accessibilityHidden(true)
    }
}

struct RollingChart:View {
    let day:DayUsage
    let mono,offline:Bool
    static func contiguousRuns(_ points:[DayUsage.Slice]) -> [Range<Int>] {
        var runs = [Range<Int>]()
        var first = 0
        for i in points.indices where i+1 == points.count || points[i].end != points[i+1].start {
            runs.append(first..<(i+1))
            first = i+1
        }
        return runs
    }
    var body:some View {
        let points = day.rolling
        let runs = Self.contiguousRuns(points)
        return Canvas { ctx,size in
            let high = max(1,points.map(\.rate).max() ?? 0)
            func x(_ date:Date) -> Double { (size.width-3)*(1+date.timeIntervalSince(day.last)/86400) }
            var previous:CGPoint?
            for run in runs {
                let short = points[run.upperBound-1].end.timeIntervalSince(points[run.lowerBound].start) < 3600
                let center = short && runs.count == 1
                for index in run {
                    let point = points[index]
                    let recent = point.start >= day.day.start && !offline
                    let ink:Color = recent ? (mono ? .white : Ink.purple) : Color(hex:0x55585F)
                    let next = CGPoint(x:x(point.end),y:center ? size.height/2 : size.height-5-(size.height-9)*point.rate/high)
                    let start = index == run.lowerBound ? CGPoint(x:x(point.start),y:next.y) : previous!
                    var path = Path()
                    path.move(to:start)
                    let middle = (start.x+next.x)/2
                    // Both controls lie between the samples, so peaks cannot overshoot.
                    path.addCurve(to:next,control1:CGPoint(x:middle,y:start.y),control2:CGPoint(x:middle,y:next.y))
                    if recent && !short {
                        var fill = path
                        fill.addLine(to:CGPoint(x:next.x,y:size.height))
                        fill.addLine(to:CGPoint(x:start.x,y:size.height))
                        fill.closeSubpath()
                        ctx.fill(fill,with:.linearGradient(Gradient(colors:[ink.opacity(0.46),ink.opacity(0.02)]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                    }
                    ctx.stroke(path,with:.color(ink),style:StrokeStyle(lineWidth:2,lineCap:.round))
                    previous = next
                }
            }
            if let last = previous {
                ctx.fill(Path(ellipseIn:CGRect(x:last.x-2.5,y:last.y-2.5,width:5,height:5)),with:.color(.white))
            }
        }
    }
}
