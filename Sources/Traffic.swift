import Foundation

enum Focus: Hashable {
    case item(Subject), nodes(Set<String>)
    func matches(_ row: Connection) -> Bool {
        switch self {
        case .item(let s): return s.matches(row)
        case .nodes(let names): return names.contains(row.node)
        }
    }
    var app: String? {
        if case .item(.app(let n)) = self { return n }
        return nil
    }
}

struct Usage {
    var proxy = 0.0, local = 0.0
    var total: Double { proxy+local }
}
struct Leader {
    let app: String
    let speed: Double
    let node: String
}
struct Share {
    var down = 0.0
    var count = 0
    func fraction(of total: Double) -> Double {
        total > 0 ? min(1,down/total) : 0
    }
}
struct Point {
    var time: Double
    var segment: Int
    var total: Pair
    var values = [Focus:Pair]()
    var leaders = [Leader]()
    var rejected: Int?
    var nodeBytes = [String:Double]()
    var counts = [String:Int]()
    var shares = [Subject:[String:Share]]()
    var wrong = Set<Subject>()
    var incidentStarts = [Subject:Date]()
    var date: Date?

    func share(_ group: NodeGroup, focus: Focus?) -> Share {
        var sum = Share()
        for node in group.names {
            switch focus {
            case .item(let id):
                if let s = shares[id]?[node] { sum.down += s.down; sum.count += s.count }
            case .nodes(let keys) where !keys.contains(node): break
            default:
                sum.down += values[.nodes([node])]?.down ?? 0
                sum.count += counts[node] ?? 0
            }
        }
        return sum
    }
    func value(_ focus: Focus?) -> Pair {
        guard let focus else { return total }
        if case .nodes(let names) = focus {
            return names.reduce(Pair()) { $0 + (values[.nodes([$1])] ?? Pair()) }
        }
        return values[focus] ?? Pair()
    }
}
struct History {
    var points = [Point]()
    var ceiling = 100*kilobyte
    private var lowerSince: Double?
    mutating func advance(to time: Double) {
        points.removeAll { time-$0.time > 300 }
        let high = points.reduce(0.0) { max($0,$1.total.down,$1.total.up) }
        let unit = high > 1000*kilobyte ? megabyte : kilobyte
        let magnitude = pow(10,floor(log10(max(1,high/unit))))
        let ticks = [1.0,1.5,2,2.5,3,4,5,6,8,10]
        let target = max(100*kilobyte, (ticks.first { high <= $0*magnitude*unit*1.04 } ?? 10)*magnitude*unit)
        if target >= ceiling {
            ceiling = target
            lowerSince = nil
        } else {
            if lowerSince == nil { lowerSince = time }
            if time-(lowerSince ?? time) >= 12 { ceiling = target; lowerSince = nil }
        }
    }
    func peaks(width: Double) -> [Int] {
        guard points.count > 2 else { return [] }
        var candidates = [Int]()
        for i in 1..<(points.count-1) {
            let p = points[i], h = p.total.down
            guard !p.leaders.isEmpty, h >= ceiling*0.25, h > points[i-1].total.down, h >= points[i+1].total.down else { continue }
            func drops(_ step: Int) -> Bool {
                var j = i+step
                while points.indices.contains(j), points[j].segment == p.segment {
                    let y = points[j].total.down
                    if y > h { break }
                    if h-y >= ceiling*0.15 { return true }
                    j += step
                }
                return false
            }
            if drops(-1) && drops(1) { candidates.append(i) }
        }
        var selected = [Int]()
        for i in candidates.sorted(by:{ points[$0].total.down > points[$1].total.down }) {
            let overlaps = selected.contains { other in
                abs(points[other].time-points[i].time)*width/300 < 23
            }
            if !overlaps {
                selected.append(i)
                if selected.count == 3 { break }
            }
        }
        return selected
    }
}

struct Line: Identifiable {
    let connection: Connection
    var speed: Pair
    var age: TimeInterval
    var id: String { connection.id }
    var bytes: Double { connection.download+connection.upload }
}

enum Column: String, CaseIterable {
    case app = "应用", target = "目标", node = "节点", speed = "速度", total = "累计", age = "时长"
    func ordered(_ rows: [Line], query: String, ascending: Bool) -> [Line] {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        return rows.filter { $0.connection.matches(q) }.sorted { a,b in
            let (x,y) = ascending ? (a,b) : (b,a)
            switch self {
            case .app: return x.connection.displayProcess.localizedStandardCompare(y.connection.displayProcess) == .orderedAscending
            case .target: return x.connection.host < y.connection.host
            case .node: return x.connection.node < y.connection.node
            case .speed: return x.speed.total < y.speed.total
            case .total: return x.bytes < y.bytes
            case .age: return x.age < y.age
            }
        }
    }
}

struct NodeGroup: Identifiable {
    let names: [String]
    var other = false
    var id: [String] { names }
    var name: String { other ? "其他 \(names.count) 个" : Region.label(names[0]) }
    var focus: Focus { .nodes(Set(names)) }
}

struct Traffic {
    var now = 0.0
    var online = false
    var history = History()
    var rows = [Line](), closed = [Line]()
    var apps = [String:Usage]()
    var icons = [String:String]()
    var groupNames = [String:String]()
    private var bundlePaths = [String:String]()
    func displayName(_ app: String) -> String { AppDisplay.name(app,path:bundlePaths[app] ?? icons[app]) }
    func title(_ id: Subject) -> String { groupNames[id.name] ?? id.host ?? displayName(id.name) }
    var order = [String]()
    var activeNodes = Set<String>()
    private var lastSample: Double?
    private var sortedAt = -Double.infinity
    private var meter = Meter()
    private var segment = 0
    private var baseline: Int?
    var rejected: Int?
    var current: Point? { history.points.last.flatMap { $0.segment == segment && online ? $0 : nil } }
    var groups: [NodeGroup] { groups(including:nil) }
    func groups(including extra: String?, frozen: [String]? = nil, slots: Int = 4) -> [NodeGroup] {
        var order = frozen ?? self.order
        if let extra, extra != direct, !extra.hasPrefix("REJECT") {
            if !order.contains(extra) { order.insert(extra,at:min(1,order.count)) }
        }
        let limit = order.count > min(3,slots) ? slots-1 : order.count
        var nodes = order.prefix(limit).map { NodeGroup(names:[$0]) }
        if order.count > limit { nodes.append(NodeGroup(names:Array(order.dropFirst(limit)),other:true)) }
        return nodes + [NodeGroup(names:[direct]),NodeGroup(names:["REJECT"])]
    }
    mutating func resume() { meter = Meter() }
    mutating func hits(_ count: Int?) {
        guard let count else { rejected = nil; return }
        if baseline == nil || count < baseline! { baseline = count }
        rejected = count - (baseline ?? count)
    }

    mutating func sample(_ sample: Sample?, time: Double, date: Date = Date(), ports: Set<Int> = []) {
        now = time
        let tick = meter.update(sample,at:time)
        if tick.rate == nil { segment += 1 }
        defer { history.advance(to:time) }
        online = sample != nil
        guard let sample else { return }
        let previous = Dictionary(rows.map { ($0.id,$0.age) },uniquingKeysWith:{ _,b in b })
        let dt = time-(lastSample ?? time)
        lastSample = time
        var next = [Line]()
        var seen = Set<String>()
        var point = Point(time:time,segment:segment,total:tick.rate ?? Pair(),rejected:rejected)
        point.date = date
        var nodes = Set<String>(), leaders = [String:[String:Double]]()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        for c in sample.rows {
            guard !c.isProbe, !ports.contains(c.metadata.sourcePort?.value ?? 0), seen.insert(c.id).inserted else { continue }
            let speed = tick.speeds[c.id] ?? Pair()
            let age = previous[c.id].map { $0+dt } ?? c.start.flatMap {
                (formatter.date(from:$0) ?? plain.date(from:$0)).map { max(0,date.timeIntervalSince($0)) }
            } ?? 0
            next.append(Line(connection:c,speed:speed,age:age))
            let node = c.node, app = c.process
            if node != direct && !node.hasPrefix("REJECT") { nodes.insert(node) }
            if let bundle = c.bundlePath { bundlePaths[app] = bundle }
            if let path = c.appPath, path.hasSuffix(".app") || icons[app] == nil { icons[app] = path }
            point.counts[node,default:0] += 1
            for id in [Subject.app(app),.host(c.host)] + c.groupIDs.map(Subject.group) {
                point.shares[id,default:[:]][node,default:Share()].count += 1
                point.shares[id,default:[:]][node,default:Share()].down += speed.down
            }
            guard let bytes = tick.bytes[c.id], bytes.total > 0 else { continue }
            if nodes.contains(node) { point.nodeBytes[node,default:0] += bytes.total }
            if node == direct { apps[app,default:Usage()].local += bytes.total }
            else { apps[app,default:Usage()].proxy += bytes.total }
            point.values[.item(.app(app)),default:Pair()] = point.values[.item(.app(app)),default:Pair()] + speed
            for id in [Subject.host(c.host)] + c.groupIDs.map(Subject.group) {
                let key = Focus.item(id)
                point.values[key,default:Pair()] = point.values[key,default:Pair()] + speed
            }
            let key = Focus.nodes([node])
            point.values[key,default:Pair()] = point.values[key,default:Pair()] + speed
            leaders[app,default:[:]][node,default:0] += speed.down
        }
        let ended = rows.filter { !seen.contains($0.id) }
        if !ended.isEmpty { closed = Array((ended+closed).prefix(200)) }
        rows = next
        if tick.rate != nil {
            point.leaders = Array(leaders.compactMap { app, rates -> Leader? in
                guard let top = rates.max(by:{ $0.value < $1.value }), top.value > 0 else { return nil }
                return Leader(app:app,speed:rates.values.reduce(0,+),node:top.key)
            }.sorted { $0.speed > $1.speed }.prefix(2))
            history.points.append(point)
        }
        activeNodes = nodes
        var totals = [String:Double]()
        for p in history.points where time-p.time <= 300 {
            for (name,bytes) in p.nodeBytes { totals[name,default:0] += bytes }
        }
        nodes.formUnion(totals.keys)
        let ranked = nodes.sorted { a,b in
            let x = totals[a] ?? 0, y = totals[b] ?? 0
            return x == y ? a < b : x > y
        }
        if time-sortedAt >= 10 || order.isEmpty {
            order = ranked
            if tick.rate != nil { sortedAt = time }
        } else { order = order.filter(nodes.contains) + ranked.filter { !order.contains($0) } }
    }
}

struct Rules: Decodable {
    struct Rule: Decodable {
        struct Extra: Decodable { let hitCount: Int? }
        var type: String?, payload: String?
        let proxy: String
        let extra: Extra?
    }
    let rules: [Rule]
    var counters: [String:Int] {
        var values = [String:Int]()
        for rule in rules where rule.proxy.hasPrefix("REJECT") {
            let type = rule.type ?? "REJECT"
            let key = rule.payload?.nonempty.map { type+"("+$0+")" } ?? type
            values[key,default:0] += rule.extra?.hitCount ?? 0
        }
        return values
    }
    var hits: Int? {
        let matching = rules.filter { $0.proxy == "REJECT" || $0.proxy.hasPrefix("REJECT-") }
        let counts = matching.compactMap { $0.extra?.hitCount }
        guard !counts.isEmpty, counts.count == matching.count else { return nil }
        return counts.reduce(0,+)
    }
}
struct Delay: Decodable { let delay: Int }

extension Destination {
    func focus(in watches: [Watch]) -> Focus? {
        guard case .watch(let token) = self, let watch = watches.first(where:{ $0.accepts(token) }) else { return nil }
        return .item(watch.id)
    }
}

struct ProxyCatalog: Decodable {
    struct Entry: Decodable { let type: String?; let all: [String]? }
    let proxies: [String:Entry]
    var names: Set<String> {
        let groups = Set(["selector","urltest","fallback","loadbalance","reject","pass","compatible"])
        return Set(proxies.filter { $0.value.all == nil && !groups.contains($0.value.type?.lowercased() ?? "") && !$0.key.hasPrefix("REJECT") }.keys).union([direct])
    }
}
