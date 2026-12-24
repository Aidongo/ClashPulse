import SwiftUI

// All demo names, addresses, counters and samples below are synthetic.
@MainActor enum Demo {
    static let japan = "东京 03", singapore = "新加坡 09"
    static let first = "chat.example", second = "code.example"
    static let jp = Location(ip:"203.0.113.18",region:"JP")
    static let sg = Location(ip:"198.51.100.27",region:"SG")
    static let apps = ["Safari","Photos","Terminal","Music","WeChat"]
    static let paths = ["/Applications/Safari.app","/System/Applications/Photos.app",
                        "/System/Applications/Utilities/Terminal.app","/System/Applications/Music.app",
                        "/Applications/WeChat.app"]
    static func row(_ i: Int, host: String, app: Int, node: String, speed: Double, mb: Double, minutes: Double) -> Line {
        let meta = Connection.Metadata(host:host,process:apps[app],processPath:paths[app]+"/Contents/MacOS/Demo")
        let c = Connection(id:String(i),metadata:meta,download:mb*megabyte,upload:0,chains:[node,"演示策略组"],
                           rule:"RuleSet",rulePayload:node == japan ? "ai" : "Match")
        return Line(connection:c,speed:Pair(down:speed*kilobyte),age:minutes*60)
    }
    static func rows(_ count: Int) -> [Line] {
        let hosts = ["video.example","api.open.example","photos.example",second,"music.example","msg.example",
                     "cdn.example","registry.example","sync.example","img.example","news.example","art.example"]
        let nodes = [japan,japan,japan,singapore,direct,direct,direct,japan,direct,direct,singapore,direct]
        let app = [0,0,1,2,3,4,0,2,1,4,0,3]
        let kb = [1946,420,310,180,160,90,72,40,28,8,0,0]
        let mb = [214,18,296,42,38,6,9,31,4,2,0.8,0.4]
        let duration = [6,12,4,2,21,48,6,1,4,48,3,21]
        return (0..<count).map { i in
            let j = i%12
            return row(i,host:i < 12 ? hosts[j] : "sample-\(i).example",app:app[j],node:nodes[j],
                       speed:i < 12 ? Double(kb[j]) : 0,mb:mb[j],minutes:Double(duration[j]))
        }
    }
    static func model(_ state: String) -> Monitor {
        let model = Monitor(source:{nil})
        var t = Traffic()
        t.online = true
        if state == "empty" { model.traffic = t; return model }
        if state == "never-connected" { return model }
        t.order = [japan,singapore]
        t.rejected = 312
        t.icons = Dictionary(uniqueKeysWithValues:zip(apps,paths))
        let usage = [486.0,312,128,64,21]
        let shares = [0.9,0.95,1,0.3,0]
        for (i,name) in apps.enumerated() {
            let amount = usage[i]*megabyte
            t.apps[name] = Usage(proxy:shares[i]*amount,local:(1-shares[i])*amount)
        }
        t.now = 300
        t.history.ceiling = 5*megabyte
        for i in 0...150 {
            let n = Double(i)
            func peak(_ center: Double, _ width: Double) -> Double { exp(-pow((n-center)/width,2)/2) }
            let noise = 0.045*sin(n*1.31)+0.037*cos(n*2.53)+0.055*sin(n*0.74)
            let browser = 0.72+1.46*peak(21,3.65)+1.1*peak(60,2.8)+1.45*peak(129,8)+noise
            let photos = 0.065+3.68*peak(96,7)+0.9*peak(104,4)
            let shell = 0.055+1.25*peak(44,3)+0.48*peak(140,5)
            let music = 0.085+0.46*(peak(1,1.4)+peak(40,1.4)+peak(78,1.4)+peak(117,1.4))
            let blend = max(0,(n-138)/12)
            let values = [browser,photos,shell,music,0.035+0.32*peak(75,2)]
            var speed = values.enumerated().map { j,v in
                v*megabyte*(1-blend)+[2.1*megabyte,0.5*megabyte,400*kilobyte,0.15*megabyte,0.05*megabyte][j]*blend
            }
            if i == 96 {
                speed[0] = 870*kilobyte
                speed[1] = 4.0*megabyte
                speed[2] = 0.10*megabyte
            }
            let down = speed.reduce(0,+)
            let up = (0.24+0.88*peak(48,4)+0.38*peak(96,7)+0.51*peak(120,3)+noise/6)
            var point = Point(time:n*2,segment:0,total:Pair(down:down,up:up*megabyte*(1-blend)+420*kilobyte*blend))
            for (j,name) in apps.enumerated() { point.values[.item(.app(name))] = Pair(down:speed[j]) }
            let sorted = speed.indices.sorted { speed[$0] > speed[$1] }
            point.leaders = sorted.prefix(2).map { Leader(app:apps[$0],speed:speed[$0],node:japan) }
            let directRate = i == 96 ? 380*kilobyte : min(down*0.28,390*kilobyte)
            let sgRate = i == 96 ? 120*kilobyte : min(down*0.6,0.12*megabyte+speed[2]*0.9)*(1-blend)+180*kilobyte*blend
            let rates = [max(0,down-sgRate-directRate),sgRate,directRate]
            point.rejected = i == 96 ? 205 : Int(Double(i)/150*312)
            if i == 96 { point.total.up = 650*kilobyte; point.time += 1 }
            point.shares[.app("Terminal")] = [japan:Share(down:speed[2]*0.66,count:6),
                                               singapore:Share(down:speed[2]*0.34,count:5)]
            point.shares[.host(first)] = [japan:Share(down:down*0.6,count:1)]
            point.counts = [japan:9,singapore:6,direct:4]
            for (j,node) in [japan,singapore,direct].enumerated() {
                point.values[.nodes([node])] = Pair(down:rates[j])
            }
            point.values[.item(.host(first))] = Pair(down:down*0.6)
            t.history.points.append(point)
        }
        t.rows = rows(12)
        t.rows[3].speed.down = 136*kilobyte
        t.rows[7].speed.down = 264*kilobyte
        for i in 12..<21 {
            t.rows.append(row(i,host:i < 17 ? "registry.example" : second,app:2,node:i < 17 ? japan : singapore,
                              speed:0,mb:0.4,minutes:1))
        }
        model.delays = [japan:48,singapore:72]
        for (host,n,location) in [(first,japan,jp),("api.open.example",japan,jp),("registry.example",japan,jp),(second,singapore,sg)] {
            model.evidence.hosts[host] = Finding(route:Route(node:n,rule:"ai"),location:location)
        }
        t.rows.append(row(71,host:first,app:0,node:japan,speed:1960,mb:22,minutes:2))
        t.rows.append(row(72,host:"git.example",app:0,node:direct,speed:10,mb:2,minutes:2))
        model.watches = [Watch(id:.host(first),last:[jp],change:sg),Watch(id:.host("git.example")),Watch(id:.app("Terminal"))]
        switch state {
        case "narrow":
            model.watches.append(Watch(id:.host("very-long-watch-name-for-width.example"),last:[sg]))
            let v6 = Location(ip:"2001:db8:abcd:1111:2222:3333:4444:5555",region:"JP")
            model.watches.append(Watch(id:.host("archive.example"),last:[v6]))
        case "narrow-focus","shared-exit":
            model.focus = .item(.app("Terminal"))
            if state == "shared-exit" { model.evidence.hosts[second]?.location = jp }
            var connection = t.rows[7].connection
            connection.rulePayload = "演示规则名称超长时应当省略"
            t.rows[7] = Line(connection:connection,speed:t.rows[7].speed,age:t.rows[7].age)
        case "focus": model.focus = .item(.app("Terminal"))
        case "node-focus": model.focus = .nodes([japan])
        case "watch-focus":
            model.focus = .item(.host(first))
            model.watches[0].change = nil
        case "no-location":
            model.evidence.hosts[first]?.location?.region = ""
            model.watches[0].change = nil
        case "offline":
            t.online = false
            t.history.points.removeLast(17)
        case "details","scroll","compact-details":
            t.rows = rows(state == "scroll" ? 500 : 64)
            if state == "compact-details" {
                t.rows[0] = row(0,host:"long-subdomain-for-layout-compact-width.very-long-example-label-to-check-truncation.example",app:0,node:"新加坡 09 特长节点名称超长示例",speed:1946,mb:214,minutes:6)
            }
            model.details = true
            model.expanded = t.rows[1]
        case "add":
            t.rows.append(row(40,host:"open.example",app:0,node:japan,speed:0,mb:0,minutes:1))
            t.rows.append(row(41,host:"openmap.example",app:1,node:direct,speed:0,mb:0,minutes:1))
            let tool = Line(connection:Connection(id:"42",metadata:.init(host:"tool.example",process:"opencode"),
                                           download:0,upload:0,chains:[singapore]),speed:Pair(),age:0)
            t.icons["opencode"] = paths[2]
            t.rows.append(tool)
            model.showAdd(); model.search = "open"
        case "many","compact","wide":
            let long = "新加坡 09 – 示例高速节点 · 超长名称展示效果"
            t.order = [japan,long,"伦敦 04","德国 05","示例 06","示例 07"]
            t.history.points[t.history.points.count-1].values[.nodes([long])] = Pair(down:120*kilobyte)
            for name in t.order.dropFirst(2) {
                t.history.points[t.history.points.count-1].values[.nodes([name])] = Pair(down:15*kilobyte)
            }
            model.watches.append(Watch(id:.host("a-very-long-demo-domain-for-truncation-and-tooltip.example")))
            t.rejected = nil
            t.history.points[t.history.points.count-1].rejected = nil
        case "measured": model.watches[0].change = nil
        case "unknown":
            model.evidence = Evidence()
            model.evidence.hosts[first] = Finding(issue:"站点不支持检测")
            model.watches[0].change = nil
        case "command-icons":
            let names = ["Atlas CLI","Studio Tool","Sync Helper","Core Service","无图标应用"]
            let assets: [String?] = ["/Demo/bin/atlas",paths[2],paths[0],nil,nil]
            t.apps = [:]
            for (i,n) in names.enumerated() {
                t.apps[n] = Usage(proxy:Double(5-i)*megabyte,local:Double(i)*kilobyte*320)
                t.icons[n] = assets[i]
                var c = Connection(id:"tool-\(i)",metadata:.init(host:"tool-\(i).example",process:n),download:3,upload:2,chains:[i == 2 ? direct : japan])
                c.resolvedName = n
                c.resolvedIcon = assets[i]
                t.rows.append(Line(connection:c,speed:Pair(),age:12))
            }
            model.watches = names.map { Watch(id:.app($0)) }
        case "app-measured":
            model.watches = [Watch(id:.app("Photos")),Watch(id:.app("Music")),Watch(id:.app("Terminal"))]
            t.rows = t.rows.filter { $0.connection.process != "Photos" || $0.connection.node != direct }
        case "direct":
            model.watches = [Watch(id:.app("Music")),Watch(id:.host("git.example"))]
        case "partial":
            model.evidence.hosts[second] = nil
            model.watches.append(Watch(id:.app("Inactive Tool"),last:[sg]))
        case "filtered":
            t.rows.append(row(102,host:"chatbox.example",app:0,node:japan,speed:0,mb:2,minutes:3))
            t.rows.append(row(103,host:"api.chatbox.example",app:0,node:japan,speed:0,mb:2,minutes:3))
            model.watches.append(Watch(id:.host("chatbox.example")))
            model.showAdd()
            model.search = "ChatBox"
        case "no-match":
            model.showAdd()
            model.search = "nonexistent"
        case "align":
            let short = "SOCKS5 演示"
            t.order[1] = short
            t.history.points[t.history.points.count-1].values[.nodes([short])] = Pair(down:180*kilobyte)
            model.delays = [:]
            t.rejected = 201
        case "ip-change": model.watches[0].change = Location(ip:"203.0.113.7",region:"JP")
        case "testing": model.testing = [japan,singapore]; model.batchSize = 2
        case "timeout": model.delays[singapore] = 0
        case "spiky":
            t.order = ["匿名测试代理节点 超长标题 01"]
            t.history.ceiling = 100*kilobyte
            for i in t.history.points.indices {
                let down = Double(2+(i*29)%12+(i%7 == 0 ? 40 : 0)+(i%13 == 1 ? 35 : 0))*kilobyte
                t.history.points[i].total = Pair(down:down,up:Double(1+i%5)*kilobyte)
                t.history.points[i].values = [.nodes([t.order[0]]):Pair(down:down*0.68),.nodes([direct]):Pair(down:down*0.24)]
                t.history.points[i].leaders = [Leader(app:"Safari",speed:down*0.68,node:t.order[0])]
            }
            model.delays = [:]
        case "untested": model.delays = [:]
        case "pending": model.queue.enqueue(first)
        default: break
        }
        t.activeNodes = Set(t.order)
        model.traffic = t
        if model.page.isSearch { model.freezeCandidates() }
        if state == "hover" { model.inspect(t.history.points[96].time) }
        if state == "edge-left" { model.inspect(t.history.points[0].time) }
        if state == "edge-right" { model.inspect(t.history.points[149].time) }
        if state == "node-hover" { model.previewNode(.nodes([singapore]),entering:true) }
        return model
    }
}
