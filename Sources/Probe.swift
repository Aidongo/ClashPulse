import Foundation
import Darwin

struct Route: Equatable {
    let node, rule: String
}
struct Finding {
    var route: Route?
    var location: Location?
    var issue = "请求失败或超时"
}

// Capture the route while TLS is negotiating. Do not wait until the TCP connection closes.
final class Probe: Buffer {
    let host: String
    private let group = DispatchGroup()
    private var route: Route?
    private let started = uptime()
    private let announce: (Int) -> Void
    init(_ host: String, announce: @escaping (Int) -> Void) {
        self.host = host
        self.announce = announce
    }
    static func match(_ rows: [Connection], host: String, port: Int) -> Route? {
        guard let c = rows.first(where:{ $0.metadata.sourcePort?.value == port && $0.metadata.network?.lowercased() != "udp" &&
            ($0.host == host || ($0.metadata.host?.nonempty == nil && $0.metadata.sniffHost?.nonempty == nil)) }),
            c.chains?.first?.nonempty != nil else { return nil }
        return Route(node:c.node,rule:c.matched)
    }
    private func lookup(_ port: Int) {
        announce(port)
        DispatchQueue.global(qos:.utility).async(group:group) {
            for delay in [0.04,0.14,0.35,0.65,1.0] {
                Thread.sleep(forTimeInterval:delay)
                guard uptime()-self.started < 4.8 else { return }
                if let rows = try? Sample.fetch().rows, let found = Self.match(rows,host:self.host,port:port) {
                    self.route = found
                    return
                }
            }
        }
    }
    func run() -> Finding {
        guard domain(host) == host else { return Finding() }
        let ok = read_trace(host,handle,Self.receive) { ptr, port in
            guard let ptr else { return }
            Unmanaged<Probe>.fromOpaque(ptr).takeUnretainedValue().lookup(Int(port))
        }
        let status = group.wait(timeout:.now()+max(0,5-(uptime()-started)))
        let matched = status == .success ? route : nil
        return Finding(route:matched,location:ok == 1 ? Location.parse(data,for:host) : nil,
                       issue:ok == 0 ? "请求失败或超时" : ok == 1 && matched == nil ? "未匹配到检测连接" : "站点不支持检测或返回格式无效")
    }
}

private let clockScale: Double = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(info.numer)/Double(info.denom)/1_000_000_000
}()
// Preserve elapsed gaps across sleep without depending on calendar-clock edits.
func uptime() -> Double { Double(mach_continuous_time())*clockScale }

struct ProbeQueue {
    private(set) var active = Set<String>()
    private var pending = [String]()
    private var last = [String:Double]()
    func busy(_ host: String) -> Bool { active.contains(host) || pending.contains(host) }
    mutating func enqueue(_ host: String) {
        if domain(host) == host && !busy(host) { pending.append(host) }
    }
    mutating func finish(_ host: String) { active.remove(host) }
    mutating func take(at now: Double, allowed: Set<String>) -> [String] {
        pending.removeAll { !allowed.contains($0) }
        last = last.filter { now-$0.value < 10 }
        let items = Array(pending.filter { last[$0] == nil }.prefix(2-active.count))
        for host in items {
            active.insert(host)
            last[host] = now
            pending.removeAll { $0 == host }
        }
        return items
    }
}

struct Evidence {
    var hosts = [String:Finding]()
    // Index retained readings by actual node, not just by request host.
    // A probe host can itself switch routes while a watch stays on its node.
    private var retained = [String:[String:Location]]()

    mutating func beginRound(keeping targets: Set<String>) -> Set<String> {
        retained = retained.filter { targets.contains($0.key) }
        for (host,finding) in hosts {
            if let node = finding.route?.node, targets.contains(node), let value = finding.location {
                retained[node,default:[:]][host] = value
            }
        }
        hosts.removeAll(keepingCapacity:true)
        return Set(retained.keys)
    }
    mutating func discard(_ node: String) {
        hosts = hosts.filter { $0.value.route?.node != node }
        retained[node] = nil
    }
    mutating func record(_ result: Finding, for host: String) {
        // Credit only the actual matched route, never the intended node.
        var record = result
        if record.route == nil || record.route?.node == direct { record.location = nil }
        hosts[host] = record
    }
    func samples(_ node: String) -> [Location] {
        if let current = retained[node] { return Array(current.values) }
        return hosts.values.compactMap { $0.route?.node == node ? $0.location : nil }
    }
    func region(_ node: String) -> String {
        if node == direct { return direct }
        let values = samples(node)
        guard !values.isEmpty else { return Region.code(node) }
        let regions = Set(values.map(\.region).filter { !$0.isEmpty })
        return regions.count == 1 ? regions.first! : ""
    }
    func resolve(_ host: String?, node: String?) -> Exit {
        let own = host.flatMap { hosts[$0] }
        guard let node = node ?? own?.route?.node else { return .unknown(own?.issue ?? "没有匹配到实际节点") }
        if node == direct { return .local }
        if own?.route?.node == node, let location = own?.location { return .measured(location) }
        if let host, let old = retained[node]?[host] { return .measured(old) }
        let locations = samples(node)
        if Set(locations.map(\.ip)).count > 1 { return .unknown("同一节点有不同实测出口") }
        if let l = locations.first(where:{ !$0.region.isEmpty }) ?? locations.first { return .measured(l) }
        let reason = own?.route?.node == node || own?.route == nil ? own?.issue : "检测连接与实际节点不一致"
        return .unknown(reason ?? hosts.values.first { $0.route?.node == node }?.issue ?? "该节点尚未测到出口")
    }
}

