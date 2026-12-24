import Foundation
import Darwin
import CryptoKit

func domain(_ raw: String) -> String? {
    let input = raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
    guard input.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
    let s = input.allSatisfy(\.isASCII) ? input : (URL(string:"https://"+input)?.host ?? "")
    var literal = in_addr()
    guard inet_aton(s,&literal) == 0 else { return nil }
    let labels = s.split(separator:".",omittingEmptySubsequences:false)
    guard s.utf8.count <= 253, labels.count >= 2, let last = labels.last, last.count >= 2,
          last.contains(where:\.isLetter), labels.allSatisfy({ label in
              (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
              label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
          }) else { return nil }
    return s
}

struct Location: Codable, Hashable {
    var ip: String
    var region: String
    static func parse(_ data: Data, for host: String) -> Self? {
        guard data.count <= 4096, let text = String(data:data,encoding:.utf8) else { return nil }
        var fields = [String:String]()
        for line in text.split(whereSeparator:\.isNewline) {
            let parts = line.split(separator:"=",maxSplits:1,omittingEmptySubsequences:false)
            guard parts.count == 2, fields.updateValue(String(parts[1]),forKey:String(parts[0])) == nil else { return nil }
        }
        var addr = in6_addr()
        guard fields["h"]?.lowercased() == host, let ip = fields["ip"], !ip.utf8.contains(0),
              inet_pton(AF_INET,ip,&addr) == 1 || inet_pton(AF_INET6,ip,&addr) == 1 else { return nil }
        let region = fields["loc"] ?? ""
        guard let ip = normalizedIP(ip) else { return nil }
        return Self(ip:ip,region:Region.valid.contains(region) ? region : "")
    }
}

enum Exit: Equatable {
    case measured(Location), unknown(String), pending, local, empty
    var location: Location? { if case .measured(let l) = self { return l }; return nil }
    var label: String {
        switch self {
        case .unknown: return "不确定"
        case .local: return "直连"
        case .empty: return "—"
        case .pending: return "检测中…"
        case .measured(let l): return l.ip
        }
    }
    var help: String {
        switch self {
        case .unknown(let why): return why
        case .measured(let l): return [Region.name(l.region),l.ip].joined(separator:" ")
        case .empty: return "暂无活动连接"
        case .pending,.local: return label
        }
    }
}

enum Subject: Codable, Hashable {
    case app(String), host(String), group(String)
    var name: String { switch self { case .app(let n),.host(let n),.group(let n): return n } }
    var host: String? { if case .host(let n) = self { return n }; return nil }
    func matches(_ c: Connection) -> Bool {
        switch self {
        case .app(let app): return c.process == app
        case .host(let host): return c.host == host
        case .group(let key): return c.groupIDs.contains(key)
        }
    }
}

struct Watch: Codable, Identifiable {
    let id: Subject
    var last = [Location]()
    var change: Location?
    var nodes: [String]?
    var groupName: String?
    var members: [Subject]?
    var expected: Expectation?
    var reference: [Location]?
    var reminders: Bool?
    var mutedUntil: Date?
    var route: SavedRoute?
    // Optional so the 3.1 file remains readable in both directions. Old
    // notification and widget URLs survive conversion from a single to a group.
    var previousTokens: [String]?
    var instanceToken: String?
    var tokens: [String] { [linkToken]+(previousTokens ?? []) }
    func accepts(_ token: String) -> Bool { linkToken == token || previousTokens?.contains(token) == true }
    var isGroup: Bool { if case .group = id { return true }; return false }
    var title: String { groupName ?? id.host ?? AppDisplay.name(id.name,path:nil) }
    func matches(_ c: Connection) -> Bool {
        guard isGroup else { return id.matches(c) }
        return (members ?? []).contains { member in
            if let host = member.host { return c.host == host || c.host.hasSuffix("."+host) }
            return member.matches(c)
        }
    }
    var linkToken: String {
        if let instanceToken { return instanceToken }
        let key = (isGroup ? "group:" : id.host == nil ? "app:" : "host:")+id.name
        return SHA256.hash(data:Data(key.utf8)).prefix(16).map { String(format:"%02x",$0) }.joined()
    }
    func recorded(_ node: String) -> Location? {
        guard node != direct, let i = nodes?.firstIndex(of:node), last.indices.contains(i),
              !last[i].ip.isEmpty else { return nil }
        return last[i]
    }
    mutating func record(_ results: [(String,Exit)]) {
        let usable = results.filter { $0.1.location != nil || $0.1 == .local }
        guard !usable.isEmpty else { return }
        if usable.count == results.count {
            update(usable.map(\.1))
            last = usable.map { $0.1.location ?? Location(ip:"",region:direct) }
            let keys = usable.map(\.0)
            if !keys.contains("") { nodes = keys }
        } else {
            for (node,exit) in usable where !node.isEmpty {
                let value = exit.location ?? Location(ip:"",region:direct)
                if let index = nodes?.firstIndex(of:node), last.indices.contains(index) {
                    if last[index].ip != value.ip { change = last[index] }
                    last[index] = value
                } else {
                    if nodes == nil { nodes = []; last = [] }
                    nodes?.append(node)
                    last.append(value)
                }
            }
        }
    }
    var previous: [Exit] {
        last.isEmpty ? [.empty] : last.map { $0.region == direct ? .local : .measured($0) }
    }
    mutating func update(_ exits: [Exit]) {
        let locations = exits.compactMap { exit in
            exit == .local ? Location(ip:"",region:direct) : exit.location
        }
        guard !locations.isEmpty, locations.count == exits.count, Set(locations) != Set(last) else { return }
        let changedRegion = locations.contains { new in
            !new.region.isEmpty && last.contains { $0.ip == new.ip && !$0.region.isEmpty && $0.region != new.region }
        }
        if !last.isEmpty, changedRegion || Set(locations.map(\.ip)) != Set(last.map(\.ip)) {
            change = last.first { !locations.contains($0) } ?? last.first
        }
        last = locations
    }
}

struct WatchFile {
    let url: URL
    #if WIDGET
    static var local: Self {
        guard let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir else {
            return Self(url:FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("watches.plist"))
        }
        let home = String(cString:directory)
        return Self(url:URL(fileURLWithPath:home).appendingPathComponent("Library/Application Support/cn.arbin.ClashPulse/watches.plist"))
    }
    #else
    static var local: Self {
        Self(url: FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("cn.arbin.ClashPulse/watches.plist"))
    }
    #endif
    func load() -> [Watch] {
        guard let bytes = try? Data(contentsOf:url),
              let list = try? PropertyListDecoder().decode([Watch].self,from:bytes) else { return [] }
        return list.filter { $0.id.host == nil || domain($0.id.name) == $0.id.name }
    }
    #if !WIDGET
    func save(_ list: [Watch]) throws {
        try secureFolder(url.deletingLastPathComponent())
        let data = try PropertyListEncoder().encode(list)
        try data.write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    #endif
}

enum Destination: Equatable {
    case dashboard, add, refresh, watch(String)
    var url: URL {
        switch self {
        case .add: return URL(string:"clashpulse-local://add")!
        case .dashboard: return URL(string:"clashpulse-local://connections")!
        case .refresh: return URL(string:"clashpulse-local://refresh")!
        case .watch(let token): return URL(string:"clashpulse-local://watch/"+token)!
        }
    }
    init?(_ url: URL) {
        guard url.scheme == "clashpulse-local" else { return nil }
        switch url.host {
        case "add": self = .add
        case "connections": self = .dashboard
        case "refresh": self = .refresh
        case "watch":
            let token = url.lastPathComponent
            guard token.count == 32 && token.allSatisfy(\.isHexDigit) else { return nil }
            self = .watch(token)
        default: return nil
        }
    }
}


extension Watch {
    var iconApp: String? {
        (members ?? [id]).compactMap { if case .app(let app) = $0 { return app }; return nil }.first
    }
    var baselineLocation: Location? {
        switch expected {
        case .ip(let ip): return reference?.first(where:{$0.ip == ip}) ?? Location(ip:ip,region:"")
        case .node(let node): return node == direct ? nil : recorded(node) ?? reference?.first
        case nil: return nil
        }
    }
    var baselineRegion: String {
        if case .node(let node) = expected { return Region.code(node).nonempty ?? baselineLocation?.region ?? "" }
        return baselineLocation?.region ?? ""
    }
}
