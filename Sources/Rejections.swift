import Foundation
import Darwin

struct Rejection: Identifiable, Equatable {
    struct Key: Hashable {
        let app, target, rule: String
    }
    let id: Key
    var count: Int
    var latest: Date?
    var name: String { id.app.isEmpty ? "—" : AppDisplay.name(id.app,path:nil) }

    enum Column: String, CaseIterable {
        case app = "应用", target = "目标", rule = "规则", count = "次数", latest = "最近"
        func ordered(_ rows:[Rejection],query:String,ascending:Bool) -> [Rejection] {
            rows.filter { row in
                query.isEmpty || [row.name,row.id.app,row.id.target,row.id.rule].contains { $0.localizedCaseInsensitiveContains(query) }
            }.sorted { a,b in
                let (l,r) = ascending ? (a,b) : (b,a)
                switch self {
                case .app: if l.name != r.name { return l.name < r.name }
                case .target: if l.id.target != r.id.target { return l.id.target < r.id.target }
                case .rule: if l.id.rule != r.id.rule { return l.id.rule < r.id.rule }
                case .count: if l.count != r.count { return l.count < r.count }
                case .latest: if l.latest != r.latest { return (l.latest ?? .distantPast) < (r.latest ?? .distantPast) }
                }
                return (a.id.target,a.id.app,a.id.rule) < (b.id.target,b.id.app,b.id.rule)
            }
        }
    }

    static func ruleName(_ rule:String) -> String {
        guard let start = rule.firstIndex(of:"("),rule.last == ")" else { return rule }
        let payload = String(rule[rule.index(after:start)...].dropLast())
        if payload.isEmpty { return String(rule[..<start]) }
        return rule[..<start].lowercased() == "network" ? payload.uppercased() : payload
    }
    private static let pattern = try! NSRegularExpression(pattern:#"^\[(?:UDP|TCP)\] [^ ()]+(?:\(([^()]+)\))? --> (\S+) match (.+?) using REJECT[^\s]*$"#)
    private struct Envelope: Decodable { let payload:String }
    static func parse(_ bytes:Data) -> Key? {
        guard bytes.range(of:Data(" using REJECT".utf8)) != nil else { return nil }
        let line: String
        if bytes.first == 123 {
            guard let payload = try? JSONDecoder().decode(Envelope.self,from:bytes).payload else { return nil }
            line = payload
        } else {
            guard let raw = String(data:bytes,encoding:.utf8) else { return nil }
            line = raw
        }
        guard let match = pattern.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)) else { return nil }
        func field(_ i:Int) -> String { Range(match.range(at:i),in:line).map { String(line[$0]) } ?? "" }
        let process = field(1)
        let app: String
        if process.hasPrefix("com.apple.Safari") { app = "Safari" }
        else if process.contains("."), let path = AppNames.index[process.lowercased()] {
            app = URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent
        } else { app = (process as NSString).lastPathComponent }
        return Key(app:app,target:field(2),rule:ruleName(field(3)))
    }
}

// Owned by one stream. No raw lines or targets enter Monitor's saved state.
final class RejectionBuffer {
    static let limit = 8192
    private var line = Data(), discard = false
    private var table = [Rejection.Key:Rejection]()
    private var serial = [Rejection.Key:Int](), sequence = 0
    private var ready = false, closed = false
    private let lock = NSLock()
    func snapshot() -> (Bool,[Rejection]) {
        lock.lock(); defer { lock.unlock() }
        return (ready,Array(table.values))
    }
    func connection(_ open:Bool) {
        lock.lock(); defer { lock.unlock() }
        ready = open && !closed
        if !open { line.removeAll(); discard = false }
    }
    func clear() {
        lock.lock(); defer { lock.unlock() }
        closed = true; ready = false; table = [:]; serial = [:]; line = Data()
    }
    func feed(_ bytes:UnsafeRawBufferPointer,at date:Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { return }
        for byte in bytes {
            if byte == 10 {
                if !discard,let key = Rejection.parse(line) {
                    if table[key] == nil && table.count == 500,let oldest = serial.min(by:{ $0.value < $1.value })?.key {
                        table[oldest] = nil; serial[oldest] = nil
                    }
                    sequence += 1
                    serial[key] = sequence
                    table[key] = Rejection(id:key,count:(table[key]?.count ?? 0)+1,latest:date)
                }
                discard = false; line.removeAll(keepingCapacity:true)
            } else if !discard {
                if line.count >= Self.limit { discard = true; line.removeAll() }
                else if byte != 13 { line.append(byte) }
            }
        }
    }
    func feed(_ data:Data) { data.withUnsafeBytes { feed($0) } }
}

private final class StreamAttempt {
    let buffer: RejectionBuffer
    private var descriptors = [Int32](repeating:-1,count:2)
    init(_ buffer:RejectionBuffer) {
        self.buffer = buffer
        descriptors.withUnsafeMutableBufferPointer { _ = pipe($0.baseAddress!) }
        for fd in descriptors where fd >= 0 { _ = fcntl(fd,F_SETFD,FD_CLOEXEC) }
    }
    deinit { for fd in descriptors where fd >= 0 { close(fd) } }
    func cancel() {
        var byte:UInt8 = 1
        if descriptors[1] >= 0 { _ = write(descriptors[1],&byte,1) }
    }
    func run() {
        guard descriptors[0] >= 0 else { return }
        read_rejections(descriptors[0],Unmanaged.passUnretained(buffer).toOpaque()) { bytes,size,count,context in
            guard let context else { return 0 }
            let buffer = Unmanaged<RejectionBuffer>.fromOpaque(context).takeUnretainedValue()
            if let bytes { buffer.feed(UnsafeRawBufferPointer(start:bytes,count:size*count)) }
            else { buffer.connection(true) }
            return size*count
        }
        buffer.connection(false)
    }
}

@MainActor final class RejectionStream {
    typealias Connect = (RejectionBuffer,@escaping () -> Void) -> () -> Void
    private let connect: Connect
    private var cancel: (() -> Void)?
    private var retry: DispatchWorkItem?
    private(set) var buffer: RejectionBuffer?
    init(connect:Connect? = nil) {
        self.connect = connect ?? { buffer,done in
            let attempt = StreamAttempt(buffer)
            DispatchQueue.global(qos:.utility).async {
                attempt.run()
                DispatchQueue.main.async { done() }
            }
            return { attempt.cancel() }
        }
    }
    func setOpen(_ open: Bool) {
        guard open != (buffer != nil) else { return }
        if open {
            let fresh = RejectionBuffer()
            buffer = fresh
            start(fresh)
        } else {
            retry?.cancel(); retry = nil
            cancel?(); cancel = nil
            buffer?.clear(); buffer = nil
        }
    }
    private func start(_ current:RejectionBuffer) {
        cancel = connect(current) { [weak self,weak current] in
            guard let self, let current, self.buffer === current else { return }
            self.cancel = nil
            let task = DispatchWorkItem { [weak self,weak current] in
                guard let current, self?.buffer === current else { return }
                self?.start(current)
            }
            self.retry = task
            DispatchQueue.main.asyncAfter(deadline:.now()+5,execute:task)
        }
    }
    deinit { cancel?(); retry?.cancel() }
}
