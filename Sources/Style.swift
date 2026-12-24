import SwiftUI
import AppKit

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red:Double(hex >> 16)/255, green:Double((hex >> 8) & 255)/255, blue:Double(hex & 255)/255)
    }
}
enum Motion {
    static func page(reduced: Bool) -> Animation {
        reduced ? .easeOut(duration:0.24) : .timingCurve(0.32,0.72,0,1,duration:0.36)
    }
    static func offset(direction: Int, reduced: Bool) -> Double { reduced ? 0 : Double(direction)*56 }
    static func transition(reduced: Bool) -> Animation? {
        reduced ? nil : .easeInOut(duration:0.12)
    }
}

enum Ink {
    static let bg = Color(hex:0x0B0C0E), panel = Color(hex:0x1A1C20)
    static let main = Color(hex:0xF2F3F5), sub = Color(hex:0x9A9EA6), weak = Color(hex:0x777C85)
    static let axis = Color(hex:0x8E939C), purple = Color(hex:0x7D87F2)
    static let local = Color(hex:0x8B9099), bar = Color(hex:0x5B6068), upload = Color(hex:0x7F848D)
    static let alert = Color(hex:0xFF5A52), warningRow = Color(hex:0xFF453A).opacity(0.12)
    static let line = Color.white.opacity(0.07)
}

extension View {
    func face(_ size: CGFloat = 13, _ weight: Font.Weight = .regular, _ color: Color = Ink.sub) -> some View {
        font(.system(size:size,weight:weight)).monospacedDigit().foregroundColor(color).lineLimit(1)
    }
    func panel(_ radius: Double = 10) -> some View {
        background(Ink.panel,in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(.white.opacity(0.1),lineWidth:1))
    }
}

struct GroupGlyph: View {
    var body: some View {
        Canvas { context,size in
            func point(_ x: Double,_ y: Double) -> CGPoint { CGPoint(x:x*size.width,y:y*size.height) }
            var path = Path()
            path.move(to:point(0.5,0.08)); path.addLine(to:point(0.95,0.30))
            path.addLine(to:point(0.5,0.52)); path.addLine(to:point(0.05,0.30)); path.closeSubpath()
            for y in [0.47,0.64] {
                path.move(to:point(0.05,y)); path.addLine(to:point(0.5,y+0.22)); path.addLine(to:point(0.95,y))
            }
            context.stroke(path,with:.foreground,style:StrokeStyle(lineWidth:size.width/13,lineCap:.round,lineJoin:.round))
        }.accessibilityLabel("组")
    }
}

struct PulseToggle: ToggleStyle {
    var showsLabel = true

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                if showsLabel {
                    configuration.label
                    Spacer(minLength:8)
                }
                Capsule().fill(configuration.isOn ? Ink.purple : Color.white.opacity(0.13))
                    .frame(width:30,height:18)
                    .measureColumn(showsLabel ? "panel:toggle" : "details:toggle")
                    .overlay(alignment:configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width:14,height:14).padding(2)
                    }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(configuration.isOn ? "开" : "关")
    }
}

// Only adjacent discs may overlap. Keep both sides of a direct icon clear.
struct ExitIcons: View {
    let codes: [String?]
    let overlap: CGFloat
    let columnKey: String
    var outlined = false

    private func spacing(before index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        return codes[index] == direct || codes[index-1] == direct ? 4 : -overlap
    }
    var body: some View {
        HStack(spacing:0) {
            ForEach(codes.indices,id:\.self) { index in
                Group {
                    if let code = codes[index] {
                        Flag(code:code,size:16)
                            .background { if outlined && code != direct { Circle().fill(Ink.bg).padding(-1) } }
                    } else {
                        Image(systemName:"questionmark.circle.fill").face(16).background(Ink.bg,in:Circle())
                    }
                }.frame(width:16,height:16)
                    .measureColumn(columnKey+":icon:\(index)")
                    .padding(.leading,spacing(before:index))
            }
        }.fixedSize()
    }
}

struct Flag: View {
    var code: String
    var size: Double = 18
    var body: some View {
        Group {
            if Region.valid.contains(code) {
                Canvas { ctx, bounds in
                    ctx.scaleBy(x:bounds.width/40,y:bounds.height/40)
                    draw(in:ctx)
                }.clipShape(Circle())
            } else if code == direct {
                Circle().fill(Color(hex:0x3B3E44))
                    .overlay(Image(systemName:"house.fill").font(.system(size:size*0.48,weight:.medium)).foregroundStyle(Color(hex:0xDBDDE2)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.18),lineWidth:0.5))
            } else {
                Image(systemName:code == "REJECT" ? "nosign" : "globe")
                    .font(.system(size:size*0.8,weight:.medium)).foregroundColor(Ink.sub)
            }
        }.frame(width:size,height:size).accessibilityLabel(code == direct ? "直连" : Region.name(code))
    }

    // Use a shared 40-unit disc so small flags have the same optical size.
    private func draw(in context: GraphicsContext) {
        let ctx = context
        let red = Color(hex:0xDF2639), blue = Color(hex:0x153D85)
        func rect(_ x: Double,_ y: Double,_ w: Double,_ h: Double,_ color: Color) {
            ctx.fill(Path(CGRect(x:x,y:y,width:w,height:h)),with:.color(color))
        }
        func dot(_ x: Double,_ y: Double,_ radius: Double,_ color: Color) {
            ctx.fill(Path(ellipseIn:CGRect(x:x-radius,y:y-radius,width:2*radius,height:2*radius)),with:.color(color))
        }
        func star(_ x: Double,_ y: Double,_ radius: Double,_ count: Int = 5) {
            var path = Path()
            for i in 0..<(count*2) {
                let angle = Double(i)*Double.pi/Double(count)
                let r = i.isMultiple(of:2) ? radius : radius*0.46
                let p = CGPoint(x:x+r*sin(angle),y:y-r*cos(angle))
                if i == 0 { path.move(to:p) } else { path.addLine(to:p) }
            }
            path.closeSubpath()
            ctx.fill(path,with:.color(.white))
        }
        func unionJack(_ width: Double,_ height: Double) {
            var clipped = ctx
            clipped.clip(to:Path(CGRect(x:0,y:0,width:width,height:height)))
            for (color,size) in [(Color.white,0.19),(red,0.075)] {
                var diagonal = Path()
                diagonal.move(to:.zero)
                diagonal.addLine(to:CGPoint(x:width,y:height))
                diagonal.move(to:CGPoint(x:0,y:height))
                diagonal.addLine(to:CGPoint(x:width,y:0))
                clipped.stroke(diagonal,with:.color(color),lineWidth:size*height)
            }
            for (color,size) in [(Color.white,0.32),(red,0.18)] {
                let r = height*size/2
                rect(0,height/2-r,width,2*r,color)
                rect(width/2-r,0,2*r,height,color)
            }
        }
        switch code {
        case "US":
            rect(0,0,40,40,.white)
            for stripe in 0...6 { rect(0,Double(stripe)*80/13,40,40.0/13,Color(hex:0xC6273C)) }
            rect(0,0,21,280.0/13,Color(hex:0x273A78))
            for row in 0...3 {
                for column in 0...3 {
                    dot(4+Double(column)*4.5+(row.isMultiple(of:2) ? 0 : 2),4+Double(row)*4.5,1,.white)
                }
            }
        case "HK":
            rect(0,0,40,40,red)
            var petals = ctx
            petals.translateBy(x:20,y:20)
            for _ in 0..<5 {
                var petal = Path()
                petal.move(to:.zero)
                petal.addCurve(to:CGPoint(x:4,y:-14),control1:CGPoint(x:-6,y:-4),control2:CGPoint(x:-4,y:-14))
                petal.addCurve(to:.zero,control1:CGPoint(x:0,y:-11),control2:CGPoint(x:9,y:-6))
                petals.fill(petal,with:.color(.white))
                petals.fill(Path(ellipseIn:CGRect(x:-1,y:-9,width:2,height:2)),with:.color(red))
                petals.rotate(by:.degrees(72))
            }
        case "TW":
            rect(0,0,40,40,red)
            rect(0,0,24,22,blue)
            star(14,13,8,12)
            dot(14,13,3.5,.white)
        case "KR":
            rect(0,0,40,40,.white)
            var seal = ctx
            seal.translateBy(x:20,y:20)
            seal.rotate(by:.degrees(33))
            seal.fill(Path(ellipseIn:CGRect(x:-9,y:-9,width:18,height:18)),with:.color(blue))
            var top = Path()
            top.addArc(center:.zero,radius:9,startAngle:.degrees(180),endAngle:.degrees(360),clockwise:false)
            seal.fill(top,with:.color(red))
            for x in [-9.0,0.0] {
                seal.fill(Path(ellipseIn:CGRect(x:x,y:-4.5,width:9,height:9)),with:.color(x < 0 ? red : blue))
            }
            for (angle,broken) in [(33.0,7),(147,2),(213,0),(327,5)] {
                var bars = ctx
                bars.translateBy(x:20,y:20)
                bars.rotate(by:.degrees(angle))
                for i in 0...2 {
                    let x = 11.5+Double(i)*2.3
                    let pieces = (broken & (1 << i)) == 0 ? [CGRect(x:x,y:-4,width:1.6,height:8)] :
                        [CGRect(x:x,y:-4,width:1.6,height:3.3),CGRect(x:x,y:0.7,width:1.6,height:3.3)]
                    for piece in pieces { bars.fill(Path(piece),with:.color(.black)) }
                }
            }
        case "GB","AU":
            rect(0,0,40,40,Color(hex:0x0B2A6B))
            if code == "GB" { unionJack(40,40) }
            else {
                unionJack(22,19)
                star(12,27,5,7)
                for (x,y) in [(30,11),(25,20),(35,18),(30,30)] { star(Double(x),Double(y),2.7,7) }
                star(32,23,1.6)
            }
        case "DE","FR","NL":
            let bands: [Color] = code == "DE" ? [.black,red,Color(hex:0xFFCE33)] :
                code == "FR" ? [blue,.white,red] : [red,.white,blue]
            rect(0,0,40,40,bands[1])
            if code == "FR" { rect(0,0,13.3,40,bands[0]); rect(26.7,0,13.3,40,bands[2]) }
            else { rect(0,0,40,13.3,bands[0]); rect(0,26.7,40,13.3,bands[2]) }
        case "CA":
            rect(0,0,40,40,red)
            rect(9,0,22,40,.white)
            let half: [(Double,Double)] = [(20,7),(22,12),(25,10),(23,18),(27,15),(27,18),(30,18),
                                            (29,21),(30,22),(25,26),(26,28),(21,27),(21,33)]
            var leaf = Path()
            leaf.move(to:CGPoint(x:20,y:7))
            for (x,y) in half + half.reversed().map({ (40-$0.0,$0.1) }) { leaf.addLine(to:CGPoint(x:x,y:y)) }
            ctx.fill(leaf,with:.color(red))
        case "JP":
            rect(0,0,40,40,Color(hex:0xE9EAEC))
            dot(20,20,10,Color(hex:0xC93A48))
        case "CH":
            rect(0,0,40,40,red)
            rect(8,16,24,8,.white)
            rect(16,8,8,24,.white)
        case "SG":
            let scarlet = Color(hex:0xCF4450)
            rect(0,0,40,40,Color(hex:0xE9EAEC))
            rect(0,0,40,20,scarlet)
            dot(14,11.5,6,.white)
            dot(16.6,11.5,5.4,scarlet)
            for i in 0..<5 {
                let angle = Double(i)*2*Double.pi/5
                dot(21+3*sin(angle),11-3*cos(angle),1.1,.white)
            }
        case "NP":
            // The double pennant has transparent cutouts even when enlarged.
            rect(0,0,40,40,Color(hex:0x173B85))
            var pennant = Path()
            pennant.move(to:.zero)
            pennant.addLine(to:CGPoint(x:36,y:18))
            pennant.addLine(to:CGPoint(x:20,y:18))
            pennant.addLine(to:CGPoint(x:44,y:40))
            pennant.addLine(to:CGPoint(x:0,y:40))
            ctx.fill(pennant,with:.color(red))
            dot(13,12,5,.white)
            dot(13,9,5,red)
            star(13,12,3,8)
            star(14,27,7,12)
        case "CQ","QO":
            // Apple Color Emoji has no flag glyph for these locale codes.
            rect(0,0,40,40,Color(hex:0x485569))
            ctx.draw(Text(code).font(.system(size:18,weight:.semibold)).foregroundColor(.white),
                     at:CGPoint(x:20,y:20))
        default:
            // Sample the opaque centre of the waving glyph before the circular clip.
            let glyphSize: CGFloat = code == "VA" ? 90 : 80
            ctx.draw(Text(Region.flag(code)).font(.system(size:glyphSize)),at:CGPoint(x:20,y:20))
        }
    }
}

enum Icons {
    static let cache: NSCache<NSString,NSImage> = {
        let c = NSCache<NSString,NSImage>()
        c.countLimit = 96
        return c
    }()
    static func load(_ path: String?, monochrome: Bool = false) -> NSImage? {
        guard let path, path.hasPrefix("/"), path.hasSuffix(".app") else { return nil }
        let aliasKey = (monochrome ? "mono:"+path : path) as NSString
        if let image = cache.object(forKey:aliasKey) { return image }
        let target = URL(fileURLWithPath:path).resolvingSymlinksInPath().path
        let key = (monochrome ? "mono:"+target : target) as NSString
        if let image = cache.object(forKey:key) {
            cache.setObject(image,forKey:aliasKey)
            return image
        }
        if monochrome {
            guard let icon = load(target),
                  let source = icon.cgImage(forProposedRect:nil,context:nil,hints:nil),
                  let ctx = CGContext(data:nil,width:64,height:64,bitsPerComponent:8,bytesPerRow:128,
                                      space:CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(source,in:CGRect(x:0,y:0,width:64,height:64))
            guard let gray = ctx.makeImage() else { return nil }
            let image = NSImage(cgImage:gray,size:NSSize(width:32,height:32))
            cache.setObject(image,forKey:key)
            if path != target { cache.setObject(image,forKey:aliasKey) }
            return image
        }
        guard InstalledApp.declaresIcon(target) else { return nil }
        let image = cropped(NSWorkspace.shared.icon(forFile:target))
        cache.setObject(image,forKey:key)
        if path != target { cache.setObject(image,forKey:aliasKey) }
        return image
    }
}

struct AppIcon: View {
    let name: String
    let path: String?
    var size: Double = 22
    var monochrome = false
    var body: some View {
        Group {
            if let icon = Icons.load(path,monochrome:monochrome) ?? Icons.load(Icons.lookup(name),monochrome:monochrome) {
                Image(nsImage:icon).resizable().interpolation(.high)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius:size*0.23).fill(Color(hex:0x373B45))
                    if let path, !path.hasSuffix(".app") {
                        Image(systemName:"terminal").font(.system(size:size*0.47,weight:.bold))
                    } else {
                        Text(String(name.prefix(1)).uppercased()).font(.system(size:size*0.55,weight:.semibold))
                    }
                }.foregroundStyle(Ink.main).padding(1)
            }
        }.frame(width:size,height:size).help(name).accessibilityLabel(name)
    }
}

struct Speed: View {
    let down: Double
    var size: Double = 48
    var body: some View {
        let (n,unit) = units(down)
        HStack(alignment:.firstTextBaseline,spacing:size/7) {
            Text(n).kerning(-size/34).face(size,.semibold,Ink.main).id(n).transition(.opacity)
            Text(unit+"/s").face(size*0.315)
        }.accessibilityElement(children:.ignore).accessibilityLabel("下载 "+volume(down,speed:true))
    }
}

struct Portion: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment:.leading) {
                Capsule().fill(Ink.line)
                Capsule().fill(color).frame(width:Double(g.size.width)*min(1,max(0,fraction)))
            }
        }
    }
}


struct AddressText: View {
    let text: String
    var width = 105.0
    var color = Ink.sub
    var body: some View {
        Text(text).face(13,.regular,color).truncationMode(.middle).minimumScaleFactor(11.0/13)
            .frame(width:width,height:18,alignment:.trailing).help(text)
    }
}

#if INTERACTION
struct ColumnBounds: PreferenceKey {
    static var defaultValue = [String:CGRect]()
    static func reduce(value: inout [String:CGRect],nextValue: () -> [String:CGRect]) { value.merge(nextValue(),uniquingKeysWith:{ _,b in b }) }
}
#endif
extension View {
    func measureColumn(_ name: String) -> some View {
        #if INTERACTION
        background(GeometryReader { g in Color.clear.preference(key:ColumnBounds.self,value:[name:g.frame(in:.named("columns"))]) })
        #else
        self
        #endif
    }
}

extension Icons {
    private static let paths: NSCache<NSString,NSString> = {
        let c = NSCache<NSString,NSString>(); c.countLimit = 256; return c
    }()
    static func lookup(_ name:String) -> String? {
        guard !name.isEmpty, !name.contains("/") else { return nil }
        let key = name.lowercased() as NSString
        if let cached = paths.object(forKey:key) { return (cached as String).nonempty }
        let app = ["claude code":"Claude","claude-code":"Claude","claude":"Claude","chatgpt":"ChatGPT","音乐":"Music","终端":"Terminal","微信":"WeChat"][name.lowercased()] ?? name
        let roots = ["/Applications","/System/Applications","/System/Applications/Utilities","/Applications/Utilities",NSHomeDirectory()+"/Applications"]
        var match = roots.lazy.map { $0+"/"+app+".app" }.first(where:InstalledApp.declaresIcon)
        #if !WIDGET
        if match == nil {
            match = NSWorkspace.shared.runningApplications.first { running in
                running.bundleIdentifier == name || running.localizedName?.caseInsensitiveCompare(app) == .orderedSame ||
                    running.bundleURL?.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(app) == .orderedSame
            }?.bundleURL?.path
        }
        #endif
        if match == nil { match = AppNames.index[app.lowercased()] }
        paths.setObject((match ?? "") as NSString,forKey:key)
        return match
    }
    // Crop the opaque artwork once, before creating either colour variant.
    private static func cropped(_ image:NSImage) -> NSImage {
        var rect = NSRect(x:0,y:0,width:128,height:128)
        guard let source = image.cgImage(forProposedRect:&rect,context:nil,hints:nil),
              let ctx = CGContext(data:nil,width:128,height:128,bitsPerComponent:8,bytesPerRow:512,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return image }
        ctx.draw(source,in:rect)
        var left = 128,right = 0,top = 128,bottom = 0
        for i in 0..<16384 where pixels[i*4+3] >= 128 {
            left = min(left,i%128); right = max(right,i%128)
            top = min(top,i/128); bottom = max(bottom,i/128)
        }
        guard right > left,bottom > top else { return image }
        let sx = CGFloat(source.width)/128,sy = CGFloat(source.height)/128
        let crop = CGRect(x:CGFloat(left)*sx,y:CGFloat(top)*sy,width:CGFloat(right-left+1)*sx,height:CGFloat(bottom-top+1)*sy)
        guard let art = source.cropping(to:crop) else { return image }
        return NSImage(cgImage:art,size:crop.size)
    }
}
