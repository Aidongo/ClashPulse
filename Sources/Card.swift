import SwiftUI

enum SizeClass { case small, medium, large }

struct Card: View {
    let data: Activity
    let family: SizeClass
    var mono = false
    var preview = false
    var placeholder = false
    private var large: Bool { family == .large }
    private var small: Bool { family == .small }
    private var sub: Color { mono ? .white.opacity(0.74) : Ink.sub }
    private func stamp(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour,.minute],from:date)
        return String(format:"%02d:%02d",parts.hour ?? 0,parts.minute ?? 0)
    }
    private var caption: String {
        if data.offline { return stamp(data.day.last)+" 起" }
        if !data.day.complete { return stamp(data.day.first)+" 起" }
        return small ? "今天 "+stamp(data.day.last) : "今天"
    }

    var body: some View {
        if placeholder {
            WidgetPlaceholder(family:family)
        } else { content }
    }
    private var content: some View {
        GeometryReader { g in
            let w = Double(g.size.width), h = Double(g.size.height)
            let inset = min(18,w*0.11)
            ZStack(alignment:.topLeading) {
                Text(preview ? "示例 · "+caption : caption).face(12,.medium,sub)
                    .minimumScaleFactor(0.75).frame(width:small ? w-87 : 126,height:16,alignment:.leading)
                    .offset(x:inset,y:15)
                amount.frame(width:small ? w-2*inset : 132,height:40,alignment:.leading).offset(x:inset,y:33)
                if !small {
                    HStack(spacing:6) {
                        Text(stamp(data.day.last)).face(11.5,.medium,sub)
                        linked(.refresh) {
                            Image(systemName:"arrow.clockwise").font(.system(size:13,weight:.semibold))
                                .foregroundStyle(sub).frame(width:22,height:24).contentShape(Rectangle())
                                .accessibilityLabel("刷新组件")
                        }
                    }.frame(width:110,alignment:.trailing).offset(x:w-124,y:11)
                }
                if (large || small) && !data.offline {
                    badges.frame(width:large ? 150 : 68,alignment:.trailing)
                        .offset(x:w-(large ? 168 : 84),y:large ? 44 : 14)
                }
                // Anchor the four rows to the bottom. Only the plot grows with the widget.
                let baseline = h-170
                let plotHeight = large ? max(0,baseline-96) : h*0.33
                if plotHeight > 0 {
                    DayChart(data:data,mono:mono,large:large)
                        .frame(width:(family == .medium ? w*0.36 : w-2*inset)+12,height:plotHeight+36)
                        .offset(x:inset-6,y:(large ? 96 : h*0.56)-6)
                }
                if large { Rectangle().fill(Ink.line).frame(height:1).offset(y:baseline+32) }
                if !small {
                    let x = large ? 18.0 : w*0.482
                    list.frame(width:w-x-18,alignment:.topLeading)
                        .offset(x:x,y:large ? baseline+39 : h*0.27)
                }
            }.frame(width:w,height:h,alignment:.topLeading)
        }.accessibilityHint("打开 Clash Pulse 看板")
    }
    @ViewBuilder var amount: some View {
        if data.offline { Text("未连接").face(25,.semibold,Ink.main) }
        else {
            let pair = units(data.day.total)
            HStack(alignment:.firstTextBaseline,spacing:4) {
                Text(pair.0).kerning(-0.8).face(32,.semibold,Ink.main)
                Text(pair.1).face(13,.medium,sub)
            }.minimumScaleFactor(0.72).accessibilityElement(children:.combine)
        }
    }
    @ViewBuilder func linked<V: View>(_ destination: Destination,@ViewBuilder label: () -> V) -> some View {
        #if WIDGET
        Link(destination:destination.url,label:label).buttonStyle(.plain)
        #else
        label()
        #endif
    }
    @ViewBuilder func badge(_ code: String) -> some View {
        if mono && code != direct && !code.isEmpty {
            Text(code).face(11,.semibold,.white).frame(width:24,height:18)
                .background(.white.opacity(0.18),in:RoundedRectangle(cornerRadius:5))
        } else { Flag(code:code) }
    }
    var badges: some View {
        let proxies = data.regions.filter { $0.code != direct }.prefix(large ? 2 : 1)
        return HStack(spacing:6) {
            ForEach(Array(proxies),id:\.code) { region in badge(region.code) }
            if data.regions.contains(where:{ $0.code == direct }) { badge(direct) }
        }
    }
    @ViewBuilder var list: some View {
        VStack(alignment:.leading,spacing:0) {
            if data.items.isEmpty {
                let top = Array(data.regions.filter { $0.code != direct }.prefix(2))+data.regions.filter { $0.code == direct }
                ForEach(top,id:\.code) { region in
                    HStack(spacing:9) {
                        badge(region.code)
                        Text(region.code == direct ? "直连" : Region.name(region.code).nonempty ?? "其他地区")
                            .face(13,.semibold,Ink.main)
                        Spacer(minLength:2)
                        Text("\(region.count) 条").face(12,.regular,sub)
                    }.frame(height:large ? 29 : 34)
                }
                if top.isEmpty { Text("暂无活动连接").face(12,.regular,sub).padding(.top,8) }
            } else {
                ForEach(data.items.prefix(large ? 4 : 3)) { item in
                    linked(.watch(item.id)) {
                        HStack(spacing:7) {
                            if item.group { GroupGlyph().foregroundStyle(sub).frame(width:18,height:18) }
                            else if item.application {
                                AppIcon(name:item.name,path:Icons.load(item.icon) == nil ? nil : item.icon,size:18,monochrome:mono)
                            } else { Flag(code:"",size:18) }
                            Text(item.name).face(13,.semibold,Ink.main).minimumScaleFactor(0.78)
                            Spacer(minLength:0)
                            outcome(item).layoutPriority(1)
                        }.frame(height:large ? 29 : 34).contentShape(Rectangle()).privacySensitive()
                            .opacity(data.offline || item.inactive ? 0.48 : 1)
                    }
                }
            }
        }
    }
    @ViewBuilder func outcome(_ item: Activity.Item) -> some View {
        let codes = item.codes.filter { !$0.isEmpty }
        if codes.isEmpty {
            Text("不确定").face(12,.regular,sub)
        } else {
            HStack(spacing:5) {
                if let previous = item.previous {
                    if large && !previous.isEmpty { badge(previous) }
                    Image(systemName:"arrow.right").face(12,.semibold,mono ? .white : Color(hex:0xE3B557))
                }
                HStack(spacing:mono ? 2 : -4) {
                    ForEach(Array(codes.prefix(large ? 3 : 2).enumerated()),id:\.offset) { _,code in badge(code) }
                    if codes.count < item.codes.count { Image(systemName:"questionmark.circle").face(12) }
                }
            }
        }
    }
}

struct WidgetPlaceholder: View {
    let family: SizeClass
    var body: some View {
        VStack(alignment:.leading,spacing:family == .medium ? 7 : 14) {
            Text("Clash Pulse").face(12,.medium,Ink.sub)
            RoundedRectangle(cornerRadius:4).fill(Ink.line).frame(width:100,height:26)
            Spacer(minLength:8)
            Rectangle().fill(Ink.line).frame(height:1)
            if family != .small {
                ForEach(0..<(family == .medium ? 2 : 3),id:\.self) { _ in
                    HStack(spacing:10) {
                        Circle().fill(Ink.line).frame(width:18,height:18)
                        RoundedRectangle(cornerRadius:3).fill(Ink.line).frame(width:88,height:10)
                        Spacer(minLength:0)
                    }
                }
            }
        }.padding(family == .medium ? 12 : 18).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .clipped().accessibilityElement(children:.ignore).accessibilityLabel("Clash Pulse，正在加载")
    }
}

struct DayChart: View {
    let data: Activity
    let mono, large: Bool
    var body: some View {
        let day = data.day
        let color: Color = data.offline ? Ink.bar : mono ? .white : Ink.purple
        Canvas { ctx,size in
            ctx.translateBy(x:6,y:6)
            let w = Double(size.width)-12, h = Double(size.height)-36
            if large {
                for hour in stride(from:0,through:24,by:6) {
                    let x = w*Double(hour)/24
                    ctx.fill(Path(CGRect(x:x,y:0,width:1,height:h)),with:.color(.white.opacity(0.06)))
                    let t = Text("\(hour)").font(.system(size:11)).monospacedDigit().foregroundColor(mono ? .white.opacity(0.7) : Ink.axis)
                    ctx.draw(t,at:CGPoint(x:x,y:h+14),anchor:hour == 0 ? .leading : hour == 24 ? .trailing : .center)
                }
            }
            ctx.fill(Path(CGRect(x:0,y:h,width:w,height:1)),with:.color(.white.opacity(0.11)))
            let buckets = day.chartBuckets
            let maxRate = buckets.map(\.rate).max() ?? 0
            var line = Path(), end = CGPoint(x:w*day.x(day.last),y:h)
            if buckets.count == 1 {
                // At this scale 15 minutes can be narrower than the dot. Give
                // the marker a short horizontal tail, without filling a spike.
                end.y = maxRate > 0 ? h*0.45 : h
                line.move(to:CGPoint(x:max(0,min(w*day.x(day.first),end.x-12)),y:end.y))
                line.addLine(to:end)
            } else {
                for (i,bucket) in buckets.enumerated() {
                    let y = h*(1-0.98*bucket.rate/max(1,maxRate))
                    let x = w*day.x(i == buckets.count-1 ? day.last : bucket.end)
                    if i == 0 { line.move(to:CGPoint(x:w*day.x(day.first),y:y)) }
                    end = CGPoint(x:x,y:y)
                    line.addLine(to:end)
                }
            }
            if !data.offline && buckets.count > 1 {
                var area = line
                area.addLine(to:CGPoint(x:end.x,y:h))
                area.addLine(to:CGPoint(x:w*day.x(day.first),y:h))
                area.closeSubpath()
                ctx.fill(area,with:.linearGradient(Gradient(colors:[color.opacity(0.4),color.opacity(0.02)]),
                    startPoint:.zero,endPoint:CGPoint(x:0,y:h)))
            }
            ctx.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
            if !data.offline {
                ctx.fill(Path(ellipseIn:CGRect(x:end.x-4,y:end.y-4,width:8,height:8)),with:.color(.white))
            }
        }.accessibilityLabel("当天流量，0 至 24 点")
    }
}
