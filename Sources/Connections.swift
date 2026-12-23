import Foundation

struct Connection: Decodable, Identifiable {
    struct Metadata: Decodable {
        let network, host, sniffHost, destinationIP, process, processPath: String?
        let destinationPort: String?
        enum CodingKeys: String, CodingKey {
            case network, host, sniffHost, destinationIP, process, processPath, destinationPort
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func field(_ key: CodingKeys) -> String? {
                guard let s = try? c.decode(String.self, forKey: key), !s.isEmpty else { return nil }
                return s
            }
            network = field(.network)
            host = field(.host)
            sniffHost = field(.sniffHost)
            destinationIP = field(.destinationIP)
            process = field(.process)
            processPath = field(.processPath)
            destinationPort = field(.destinationPort) ?? (try? c.decode(Int.self, forKey: .destinationPort)).map(String.init)
        }
    }
    let id: String
    let metadata: Metadata
    let download, upload: Double
    let chains: [String]?
    let rule, start: String?
    var node: String { chains?.first ?? "未报告" }
    var path: String { chains?.reversed().joined(separator: " → ") ?? "" }
    var process: String { metadata.process ?? metadata.processPath.map { ($0 as NSString).lastPathComponent } ?? "未知进程" }
    var host: String { metadata.host ?? metadata.sniffHost ?? metadata.destinationIP ?? "未知目标" }
    var target: String { host + (metadata.destinationPort.map { ":" + $0 } ?? "") }
    var direct: Bool { node == "DIRECT" }
    func matches(_ query: String) -> Bool {
        query.isEmpty || [target, process, path, rule ?? "", metadata.network ?? ""].contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct Sample: Decodable {
    let downloadTotal, uploadTotal: Double
    let connections: [Connection]?
    var rows: [Connection] { connections ?? [] }

    static func fetch() throws -> Sample {
        let data = NSMutableData()
        let result = read_connections(Unmanaged.passUnretained(data).toOpaque()) { bytes, size, n, handle in
            guard let bytes, let handle else { return 0 }
            let buffer = Unmanaged<NSMutableData>.fromOpaque(handle).takeUnretainedValue()
            let length = size * n
            guard length <= 16 * 1024 * 1024 - buffer.length else { return 0 }
            buffer.append(bytes, length: length)
            return length
        }
        guard result == 1 else { throw URLError(.cannotConnectToHost) }
        return try JSONDecoder().decode(Sample.self, from: data as Data)
    }
}

struct Meter {
    private var last: (Double, Double, Double)?
    private var history = [Pair]()
    mutating func update(_ sample: Sample?, at t: Double = ProcessInfo.processInfo.systemUptime) -> Summary {
        guard let s = sample else {
            last = nil
            history = []
            return .blank
        }
        var rate: Pair?
        if let (time, down, up) = last, t > time, t-time < 10, s.downloadTotal >= down, s.uploadTotal >= up {
            let pair = Pair(down: (s.downloadTotal-down)/(t-time), up: (s.uploadTotal-up)/(t-time))
            rate = pair
            history = Array((history + [pair]).suffix(30))
        } else { history = [] }
        last = (t, s.downloadTotal, s.uploadTotal)
        return Summary(date: Date(), count: s.rows.count, rate: rate, history: history)
    }
}
