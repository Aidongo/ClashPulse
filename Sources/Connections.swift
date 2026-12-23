import Foundation

struct Connection: Decodable, Identifiable {
    struct Metadata: Decodable {
        var host, sniffHost, destinationIP, process, processPath, network: String?
        var sourcePort, destinationPort: Port?
        enum Port: Decodable {
            case number(Int)
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let n = try? c.decode(Int.self) { self = .number(n) }
                else { self = .number(Int(try c.decode(String.self)) ?? 0) }
            }
            var value: Int { switch self { case .number(let n): return n } }
        }
    }
    let id: String
    var metadata: Metadata
    var download, upload: Double
    var chains: [String]?
    var rule, start, rulePayload: String?
    var node: String { chains?.first ?? "未报告" }
    var groups: String { chains?.dropFirst().reversed().joined(separator:" → ") ?? "" }
    var matched: String { rulePayload?.nonempty ?? rule?.nonempty ?? "—" }
    private enum CodingKeys: String, CodingKey {
        case id, metadata, download, upload, chains, rule, start, rulePayload
    }
    var groupIDs = Set<String>()
    var resolvedName: String?
    var resolvedIcon: String?
    var appPath: String? { resolvedName == nil ? bundlePath : resolvedIcon }
    var bundlePath: String? {
        guard let path = metadata.processPath, path.hasPrefix("/"),
              let end = path.range(of:".app/", options:.caseInsensitive)?.upperBound else { return nil }
        return String(path[..<end].dropLast())
    }
    var process: String {
        if let resolvedName { return resolvedName }
        if let path = bundlePath { return ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
        let raw = metadata.process?.nonempty ?? metadata.processPath?.nonempty ?? "未知进程"
        return (raw as NSString).lastPathComponent
    }
    var displayProcess: String { AppDisplay.name(process,path:bundlePath ?? appPath) }
    var host: String {
        (metadata.host?.nonempty ?? metadata.sniffHost?.nonempty ?? metadata.destinationIP?.nonempty ?? "未知目标").lowercased()
    }
    var target: String { host + (metadata.destinationPort.map { ":\($0.value)" } ?? "") }
    var isProbe: Bool {
        ["ClashPulse","PulseWidget"].contains(process) || metadata.process == "ClashPulse"
    }
    func matches(_ query: String) -> Bool {
        query.isEmpty || [target,process,displayProcess,node,groups,matched,rule ?? "",Region.label(node)].contains {
            $0.localizedCaseInsensitiveContains(query)
        }
    }
}
extension String { var nonempty: String? { isEmpty ? nil : self } }

class Buffer {
    var data = Data()
    var handle: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
    static let receive: Receiver = { bytes, size, count, context in
        guard let bytes, let context, size > 0 else { return 0 }
        let buffer = Unmanaged<Buffer>.fromOpaque(context).takeUnretainedValue()
        guard count <= (16*1024*1024-buffer.data.count)/size else { return 0 }
        buffer.data.append(contentsOf: UnsafeRawBufferPointer(start:bytes,count:size*count))
        return size*count
    }
    func decode<T: Decodable>(_ type: T.Type, _ request: (UnsafeMutableRawPointer, Receiver) -> Int32) throws -> T {
        guard request(handle,Self.receive) == 1 else { throw URLError(.cannotConnectToHost) }
        return try JSONDecoder().decode(type,from:data)
    }
}

struct Sample: Decodable {
    let downloadTotal, uploadTotal: Double
    var connections: [Connection]?
    var rows: [Connection] { connections ?? [] }
    static func fetch() throws -> Sample { try Buffer().decode(Self.self,read_connections) }
}

struct Tick {
    let time: Double
    let rate: Pair?
    var speeds: [String:Pair] = [:]
    var bytes: [String:Pair] = [:]
}

struct Meter {
    private var last: (time:Double, sample:Sample)?
    mutating func update(_ sample: Sample?, at time: Double) -> Tick {
        defer { last = sample.map { (time,$0) } }
        guard let s = sample, let prev = last, time > prev.time, time-prev.time < 10,
              s.downloadTotal >= prev.sample.downloadTotal, s.uploadTotal >= prev.sample.uploadTotal
        else { return Tick(time:time,rate:nil) }
        let dt = time-prev.time
        var tick = Tick(time:time,rate:Pair(down:(s.downloadTotal-prev.sample.downloadTotal)/dt,
                                          up:(s.uploadTotal-prev.sample.uploadTotal)/dt))
        let old = Dictionary(prev.sample.rows.map { ($0.id,$0) },uniquingKeysWith:{ _,b in b })
        for row in s.rows {
            let down = max(0,row.download-(old[row.id]?.download ?? 0))
            let up = max(0,row.upload-(old[row.id]?.upload ?? 0))
            tick.bytes[row.id] = Pair(down:down,up:up)
            tick.speeds[row.id] = Pair(down:down/dt,up:up/dt)
        }
        return tick
    }
}

// Display strings must never replace process keys in traffic, watches or links.
enum AppDisplay {
    private static let cache: NSCache<NSString,NSString> = {
        let cache = NSCache<NSString,NSString>()
        cache.countLimit = 512
        return cache
    }()

    static func name(_ key: String, path: String?) -> String {
        let fallback = String(key.drop(while:{ $0 == "." })).nonempty ?? "未知进程"
        let token = (key+"\0"+(path ?? "")) as NSString
        if let value = cache.object(forKey:token) { return value as String }
        var result = fallback
        // A command can borrow a related app's icon without taking its name.
        if let bundle = path ?? installedPath(key),
           (bundle as NSString).lastPathComponent == key+".app" {
            let finder = FileManager.default.displayName(atPath:bundle)
            let title = finder.hasSuffix(".app") ? String(finder.dropLast(4)) : finder
            result = String(title.drop(while:{ $0 == "." })).nonempty ?? fallback
        }
        cache.setObject(result as NSString,forKey:token)
        return result
    }

    // Inactive watches retain only the original name, never an executable path.
    private static func installedPath(_ key: String) -> String? {
        guard !key.contains("/"), !key.isEmpty else { return nil }
        let roots = ["/Applications","/System/Applications","/System/Applications/Utilities",
                     "/Applications/Utilities",NSHomeDirectory()+"/Applications"]
        return roots.lazy.map { $0+"/"+key+".app" }.first { FileManager.default.fileExists(atPath:$0) }
    }
}
