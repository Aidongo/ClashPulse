import AppKit
import SwiftUI

enum WidgetState: String, CaseIterable {
    case full, mono, offline, empty, fresh, recent

    var fixture: Activity {
        var d = Activity.demo
        switch self {
        case .offline:
            d.offline = true
            d.regions = []
            d.items = d.items.map { .init(name:$0.name,application:$0.application,icon:$0.icon,codes:[],previous:nil,id:$0.id) }
        case .empty: d.items = []
        case .fresh:
            d.day = DayUsage(day:d.day.day,intervals:[],first:d.date,last:d.date)
            d.items = []
        case .recent:
            let start = d.date.addingTimeInterval(-17*60)
            var ledger = Ledger()
            for (seconds,mb) in [(0,0),(1,7),(4,9),(16,10),(32,24),(37,28),(56,33),(899,260),(900,270),(1019,295),(1020,320)] {
                d.day = ledger.update(Sample(downloadTotal:Double(mb)*megabyte,uploadTotal:0),
                                     at:start.addingTimeInterval(Double(seconds)))
            }
            precondition(d.day.total == 320*megabyte && d.day.first == start && d.day.chartBuckets.count == 1)
        default: break
        }
        return d
    }
}

struct Gallery: View {
    var state: WidgetState?
    func tile(_ family: SizeClass, _ x: Double, _ y: Double, _ mode: WidgetState = .full) -> some View {
        let style = state ?? mode
        return Card(data:style.fixture,family:family,mono:style == .mono)
            .frame(width:family == .small ? 164 : 344,height:family == .large ? 344 : 164)
            .saturation(style == .mono ? 0 : 1)
            .background(style == .mono ? .white.opacity(0.15) : Color(hex:0x0F1013))
            .clipShape(RoundedRectangle(cornerRadius:22))
            .offset(x:x,y:y)
    }
    func note(_ text: String,_ x: Double,_ y: Double) -> some View {
        Text(text).face(13,.regular,Color(hex:0xD5D9E4)).offset(x:x,y:y)
    }
    var body: some View {
        ZStack(alignment:.topLeading) {
            Color(hex:0x2A3042)
            RadialGradient(colors:[Color(hex:0x6B4F74),.clear],center:UnitPoint(x:0.9,y:0.9),startRadius:0,endRadius:780)
            RadialGradient(colors:[Color(hex:0x5B6F95),.clear],center:UnitPoint(x:0.15,y:0.1),startRadius:0,endRadius:700)
            tile(.large,90,90)
            tile(.medium,464,90)
            tile(.small,464,290)
            note("大号",90,446)
            note("中号",464,262)
            note("小号",464,466)
            if state == .recent { note("安装后 17 分钟，期间刷新 10 次 · 虚构数据",90,40) }
            if state == nil {
                tile(.small,644,290,.offline)
                note("断线",644,466)
                tile(.medium,90,540,.mono)
                tile(.small,464,540,.mono)
                note("点开其他窗口后，系统会把桌面组件变成单色",90,716)
                note("示例使用虚构数据",90,828)
            }
        }.frame(width:900,height:state == nil ? 880 : 540)
    }
}

struct FlagGallery: View {
    static let codes = ["US","HK","TW","KR","GB","DE","FR","NL","CA","AU","JP","SG","BR","IN"]
    var body: some View {
        ZStack(alignment:.topLeading) {
            Ink.bg
            Text("出口国旗").face(16,.semibold,Ink.main).offset(x:26,y:18)
            Text("自绘").face(12).offset(x:106,y:22)
            Text("圆形裁切").face(12).offset(x:746,y:22)
            Rectangle().fill(Ink.line).frame(width:1,height:140).offset(x:714,y:20)
            ForEach([16,18],id:\.self) { size in
                let y = size == 16 ? 100.0 : 146.0
                Text("\(size) pt").face(13).position(x:48,y:y)
            }
            ForEach(Array(Self.codes.enumerated()),id:\.offset) { i,code in
                let x = 116.0+Double(i)*51+(i >= 12 ? 16 : 0)
                Text(code).face(12,.medium,Ink.sub).position(x:x,y:62)
                Flag(code:code,size:16).position(x:x,y:100)
                Flag(code:code,size:18).position(x:x,y:146)
            }
        }
    }
}

@main @MainActor enum Interaction {
    static func runLoop(_ interval: Double = 0.05) {
        RunLoop.main.run(until:Date(timeIntervalSinceNow:interval))
    }
    static func png<V:View>(_ view: V, _ name: String, size: CGSize = CGSize(width:1240,height:880), crop: CGRect? = nil) throws {
        let rect = CGRect(origin:.zero,size:size)
        let window = NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named:.darkAqua)
        let host = NSHostingView(rootView:view.environment(\.displayScale,2).environment(\.colorScheme,.dark))
        window.contentView = host
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded()
        runLoop()
        host.displayIfNeeded()
        let area = crop ?? rect
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(area.width)*2,pixelsHigh:Int(area.height)*2,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        rep.size = area.size
        host.cacheDisplay(in:area,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/acceptance/\(name).png"))
        window.close()
    }
    static func capture(_ state: String,_ name: String,_ note: String = "",width: Double = 1140,height: Double = 740) throws {
        let model = Demo.model(state)
        let window = ZStack(alignment:.topLeading) {
            Dashboard(model:model)
            HStack(spacing:8) {
                ForEach([0xFF5F57,0xFEBC2E,0x28C840],id:\.self) { color in
                    Circle().fill(Color(hex:color)).frame(width:12,height:12)
                }
            }.padding(18)
        }.frame(width:width,height:height)
        if note.isEmpty {
            try png(window,name,size:CGSize(width:width,height:height))
        } else {
            let sheet = VStack(spacing:14) {
                window.clipShape(RoundedRectangle(cornerRadius:11))
                    .overlay(RoundedRectangle(cornerRadius:11).stroke(.white.opacity(0.1),lineWidth:1))
                Text(note+"，示例使用虚构数据").face(12)
            }.frame(width:1240,height:880).background(Color(hex:0x26282C))
            try png(sheet,name)
        }
    }
    static func main() throws {
        if CommandLine.arguments.contains("--three-two") { NSApplication.shared.setActivationPolicy(.prohibited); try threeTwo(); return }
        if CommandLine.arguments.contains("--page-frames") { NSApplication.shared.setActivationPolicy(.prohibited); try pageFrames32(); return }
        if CommandLine.arguments.contains("--status-loop") { statusLoop(); return }
        if CommandLine.arguments.contains("--prepare-update") || CommandLine.arguments.contains("--background") || CommandLine.arguments.contains("--test-login-register") { App.main(); return }
        if CommandLine.arguments.contains("--status-buttons") { NSApplication.shared.setActivationPolicy(.prohibited); try actualStatusButtons(); return }
        if CommandLine.arguments.contains("--three-one") {
            NSApplication.shared.setActivationPolicy(.prohibited)
            try threeOne(); return
        }
        if let mode = CommandLine.arguments.dropFirst().first,
           ["--test-menu","--test-quit","--test-refresh","--register-widget","--test-update"].contains(mode) {
            menuTest(mode)
            return
        }
        if CommandLine.arguments.contains("--runtime") { NSApplication.shared.setActivationPolicy(.prohibited); runtimeModes(); return }
        if CommandLine.arguments.contains("--ax") { accessibility(); return }
        NSApplication.shared.setActivationPolicy(.prohibited)
        windowSizing()
        controls()
        if CommandLine.arguments.contains("--controls") { return }
        try behavior()
        scrolling()
        for (index,state) in ["command-icons","app-measured","direct","filtered","partial","no-match","align"].enumerated() {
            let model = Demo.model(state)
            let area = state == "align" ? CGRect(x:0,y:0,width:1140,height:150) :
                CGRect(x:0,y:492,width:1140,height:248)
            try png(Dashboard(model:model).frame(width:1140,height:740),"\(index+27)-\(state)",
                    size:CGSize(width:1140,height:740),crop:area)
        }
        if CommandLine.arguments.contains("--revision") { return }
        try capture("home","01-home","默认状态")
        try capture("hover","02-hover","鼠标停在高峰上")
        try capture("focus","03-focus-app","点选「终端」后")
        try capture("details","04-details","连接明细，点开了一条")
        try capture("add","05-add","添加关注")
        try capture("offline","06-offline","断线状态")
        try png(Gallery(),"07-widgets",size:CGSize(width:900,height:880))
        try capture("compact","35-960x640",width:960,height:640)
        try capture("wide","09-1440x900",width:1440,height:900)
        for (i,state) in ["empty","measured","unknown","country-change","ip-change","many","testing","timeout",
                          "untested","never-connected","pending"].enumerated() {
            try capture(state,"\(i+10)-\(state)")
        }
        for (i,state) in zip([38,21,22,39,40,50],WidgetState.allCases) {
            try png(Gallery(state:state),"\(i)-widgets-\(state.rawValue)",size:CGSize(width:900,height:540))
        }
        try capture("node-focus","23-focus-node")
        try capture("watch-focus","24-focus-watch")
        try capture("compact-details","25-details-960x640",width:960,height:640)
        try capture("no-location","26-measured-no-location")
        try capture("node-hover","08-node-hover","鼠标移到节点上")
        try capture("spiky","34-low-speed-spikes-one-proxy")
        try capture("edge-left","36-hover-left-960x640",width:960,height:640)
        try capture("edge-right","37-hover-right-960x640",width:960,height:640)
        for (i,state) in ["narrow","narrow-focus","hover","add","compact-details","offline"].enumerated() {
            try capture(state,"\(41+i)-\(state)-720x640",width:720,height:640)
        }
        try capture("compact","47-many-761x849",width:761,height:849)
        try capture("narrow","48-forced-600x640",width:600,height:640)
        try verifyLeftEdge()
        verifyFlagDiscs()
        try png(FlagGallery(),"49-flags-16pt-18pt",size:CGSize(width:850,height:188))
        try capture("shared-exit","51-shared-exit-720x640",width:720,height:640)
        try png(Card(data:Activity.demo,family:.large).background(Color(hex:0x0F1013))
                    .clipShape(RoundedRectangle(cornerRadius:22)),
                "52-widget-large-344x364",size:CGSize(width:344,height:364))
        try capture("home","53-home-760x850",width:760,height:850)
        verifyLargeWidgets()
        try writeIndex()
        try threeOne()
        try threeTwo()
        print("Rendered synthetic SwiftUI states at 2x")
    }
}

extension Interaction {
    static func verifyLargeWidgets() {
        for height in [320,344,364] {
            for state in WidgetState.allCases {
                let renderer = ImageRenderer(content:Card(data:state.fixture,family:.large,mono:state == .mono)
                    .frame(width:344,height:Double(height)))
                renderer.scale = 2
                let image = NSBitmapImageRep(cgImage:renderer.cgImage!)
                // The card is transparent outside its content. Read the actual
                // foreground pixels rather than repeating the layout calculation.
                func visible(_ y: Int) -> Bool {
                    for x in stride(from:36,to:652,by:2) {
                        if image.colorAt(x:x,y:y)!.alphaComponent > 0.3 { return true }
                    }
                    return false
                }
                let rows = state == .empty || state == .fresh ? 3 : 4
                for row in 0..<rows {
                    let center = (height-131+29*row+14)*2
                    check(visible(center),"large widget row \(row) at \(height) \(state)")
                }
                let last = (0..<height*2).reversed().first(where:visible)!
                let margin = Double(height*2-1-last)/2
                check(margin >= 16,"large widget bottom \(margin)")
                if state == .full { print("PASS 344x\(height) large 4 rows bottom \(margin)pt") }
            }
        }
        print("PASS large widget all 6 states at 3 heights")
    }

    static func verifyFlagDiscs() {
        let codes = Region.valid.sorted()
        for size in [16,18] {
            let grid = ZStack(alignment:.topLeading) {
                Color.clear
                ForEach(Array(codes.enumerated()),id:\.offset) { i,code in
                    Flag(code:code,size:Double(size))
                        .position(x:Double(i%16*24+12),y:Double(i/16*24+12))
                }
            }.frame(width:384,height:Double((codes.count+15)/16*24))
            let renderer = ImageRenderer(content:grid)
            renderer.scale = 2
            let image = NSBitmapImageRep(cgImage:renderer.cgImage!)
            for (i,code) in codes.enumerated() {
                let cx = i%16*48+24, cy = i/16*48+24
                for y in -20..<20 {
                    for x in -20..<20 {
                        let distance = hypot(Double(x)+0.5,Double(y)+0.5)
                        if abs(distance-Double(size)) <= 1 { continue } // Antialiased edge.
                        let alpha = image.colorAt(x:cx+x,y:cy+y)!.alphaComponent
                        check(distance < Double(size) ? alpha >= 0.99 : alpha == 0,"disc \(code) \(size)pt")
                    }
                }
            }
        }
        print("PASS flag discs \(codes.count) codes at 16pt and 18pt")
    }

    static func verifyLeftEdge() throws {
        func read(_ name: String) throws -> NSBitmapImageRep {
            let data = try Data(contentsOf:URL(fileURLWithPath:".build/acceptance/\(name).png"))
            guard let image = NSBitmapImageRep(data:data) else { throw CocoaError(.fileReadCorruptFile) }
            return image
        }
        let full = try read("41-narrow-720x640"), forced = try read("48-forced-600x640")
        check(full.pixelsHigh == forced.pixelsHigh && full.pixelsWide > forced.pixelsWide &&
              full.bitsPerPixel == forced.bitsPerPixel,"matching crop formats")
        let bytes = forced.pixelsWide*forced.bitsPerPixel/8
        for row in 0..<forced.pixelsHigh {
            let a = full.bitmapData!+row*full.bytesPerRow
            let b = forced.bitmapData!+row*forced.bytesPerRow
            if memcmp(a,b,bytes) == 0 { continue }
            // Clipping the Canvas changes gradient rounding by one channel level.
            check((0..<bytes).allSatisfy { abs(Int(a[$0])-Int(b[$0])) <= 1 },"left edge at row \(row)")
        }
        print("PASS forced width 600 matches left 1200x1280 pixels within 1/255")
    }

    static func writeIndex() throws {
        let folder = URL(fileURLWithPath:".build/acceptance").standardizedFileURL
        let names = [
            "首页","高峰悬停","应用聚焦","连接明细","添加关注","断线","桌面组件","节点预览",
            "大窗口","空状态","实测","不确定","国家变化","仅换 IP","多节点","测速中","测速超时",
            "未测速","从未连上","检测中","组件单色","组件断线","节点聚焦","关注项聚焦","960 点明细",
            "实测无地区","命令行和无图标应用","关注应用与多出口","直连","过滤结果和已关注排序",
            "部分未知和无活动应用","无匹配","节点名称与拦截次数","低速毛刺和单代理","960 点首页",
            "960 点左端悬停","960 点右端悬停","组件全色","组件无关注项","组件刚安装",
            "最小窗口首页","最小窗口点选","最小窗口悬停","最小窗口添加关注","最小窗口明细","最小窗口断线",
            "761 点多节点","强制压窄至 600 点","14 种圆形国旗，16 和 18 点","安装 17 分钟内刷新 10 次","合并节点共用一个出口",
            "大号组件 344 × 364","760 × 850 看板"
        ]
        let paths = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        var lines = ["# Clash Pulse 验收截图","",
                     "01 至 08 对应设计稿。全部取自虚构数据的 SwiftUI 视图。窗口外框和红黄绿按钮由测试绘制。组件使用共用视图，单色为模拟渲染。27 至 33 为局部放大检查用图。","",
                     "| 状态 | 像素 | 文件 |","|---|---|---|"]
        for (i,title) in names.enumerated() {
            let n = i+1
            let prefix = String(format:"%02d-",n)
            guard let url = paths.first(where:{ $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "png" }),
                  let image = NSBitmapImageRep(data:try Data(contentsOf:url)) else { throw CocoaError(.fileReadUnknown) }
            let expected: (Int,Int)
            switch n {
            case 7: expected = (1800,1760)
            case 1...6,8: expected = (2480,1760)
            case 21,22,38...40,50: expected = (1800,1080)
            case 9: expected = (2880,1800)
            case 25,35...37: expected = (1920,1280)
            case 27...32: expected = (2280,496)
            case 33: expected = (2280,300)
            case 41...46,51: expected = (1440,1280)
            case 47: expected = (1522,1698)
            case 48: expected = (1200,1280)
            case 49: expected = (1700,376)
            case 52: expected = (688,728)
            case 53: expected = (1520,1700)
            default: expected = (2280,1480)
            }
            check((image.pixelsWide,image.pixelsHigh) == expected,"2x "+title)
            lines.append("| \(n) [\(title)](\(url.lastPathComponent)) | \(expected.0) × \(expected.1) | \u{60}\(url.lastPathComponent)\u{60} |")
        }
        try lines.joined(separator:"\n").write(to:folder.appendingPathComponent("截图索引.md"),atomically:true,encoding:.utf8)
        print("PASS \(names.count) × Retina sizes and paths")
    }
}
