import Foundation
import Darwin

private let quarterHour: TimeInterval = 15*60

private func bucketStart(_ date: Date, from midnight: Date) -> Date {
    midnight.addingTimeInterval(floor(date.timeIntervalSince(midnight)/quarterHour)*quarterHour)
}

struct IntervalUsage: Codable {
    let start, end: Date
    let down, up: Double
    var bytes: Double { down+up }
    init(start: Date, end: Date, bytes: Double) { self.init(start:start,end:end,down:bytes,up:0) }
    init(start: Date, end: Date, down: Double, up: Double) {
        self.start = start; self.end = end; self.down = down; self.up = up
    }
    enum CodingKeys: String, CodingKey { case start,end,bytes,down,up }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        start = try c.decode(Date.self,forKey:.start); end = try c.decode(Date.self,forKey:.end)
        down = try c.decodeIfPresent(Double.self,forKey:.down) ?? c.decode(Double.self,forKey:.bytes)
        up = try c.decodeIfPresent(Double.self,forKey:.up) ?? 0
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        try c.encode(start,forKey:.start); try c.encode(end,forKey:.end)
        try c.encode(down,forKey:.down); try c.encode(up,forKey:.up)
        try c.encode(bytes,forKey:.bytes) // Old widget decoders can still read a segment.
    }
    var rate: Double { bytes / max(end.timeIntervalSince(start),0.001) }

    func clipped(to bounds: DateInterval) -> Self? {
        let a = max(start,bounds.start), b = min(end,bounds.end)
        guard b > a else { return nil }
        if a == start && b == end { return self }
        let scale = b.timeIntervalSince(a)/end.timeIntervalSince(start)
        return Self(start:a,end:b,down:down*scale,up:up*scale)
    }
}

struct DayUsage {
    let day: DateInterval
    let intervals: [IntervalUsage]
    let first: Date
    let last: Date
    var history: [IntervalUsage] = []
    var download: Double { intervals.reduce(0) { $0+$1.down } }
    var upload: Double { intervals.reduce(0) { $0+$1.up } }
    var total: Double { download+upload }
    var complete: Bool { first <= day.start }
    func x(_ time: Date) -> Double { max(0,min(1,time.timeIntervalSince(day.start)/day.duration)) }

    struct Bucket {
        let start: Date
        var end: Date
        var bytes = 0.0
        var covered: TimeInterval = 0
        var rate: Double { bytes/covered }
    }

    // Intervals are ordered and non-overlapping. Sum observed seconds, so a
    // partial bucket (or a gap in an older ledger) never implies zero traffic.
    var chartBuckets: [Bucket] {
        var result = [Bucket]()
        for interval in intervals where interval.end > interval.start {
            var cursor = interval.start
            var boundary = bucketStart(cursor,from:day.start)
            while cursor < interval.end {
                let next = boundary.addingTimeInterval(quarterHour)
                let end = min(interval.end,next)
                if result.last?.start != boundary { result.append(Bucket(start:boundary,end:end)) }
                let i = result.count-1
                let duration = end.timeIntervalSince(cursor)
                result[i].bytes += interval.bytes*(duration/interval.end.timeIntervalSince(interval.start))
                result[i].covered += duration
                result[i].end = end
                boundary = next
                cursor = end
            }
        }
        if result.count > 1, result.last!.covered < 5*60 {
            let tail = result.removeLast()
            let i = result.count-1
            result[i].end = tail.end
            result[i].bytes += tail.bytes
            result[i].covered += tail.covered
        }
        return result
    }
}

// Host-owned accounting. The widget projects the same baseline without writing it.
struct Ledger: Codable {
    private(set) var timestamp: Date?
    var ledgerID: String?
    var clearedAt: Date?
    var running: Bool?
    private var down = 0.0, up = 0.0
    private(set) var intervals = [IntervalUsage]()

    mutating func update(_ sample: Sample?, at now: Date, calendar: Calendar = .current) -> DayUsage {
        let today = calendar.dateInterval(of:.day,for:now)!
        let yesterday = calendar.date(byAdding:.day,value:-1,to:today.start)!
        if let old = timestamp, now < old {
            // A clock change must not turn a negative interval into traffic.
            intervals.removeAll { $0.end > now }
            timestamp = nil
        }
        if let sample, timestamp == nil || now > timestamp! {
            let d = max(0,sample.downloadTotal), u = max(0,sample.uploadTotal)
            if let old = timestamp {
                let reset = d < down || u < up
                let step = IntervalUsage(start:old,end:now,down:reset ? d : d-down,up:reset ? u : u-up)
                let previous = DateInterval(start:yesterday,end:today.start)
                if let slice = step.clipped(to:previous) { intervals.append(slice) }
                if let slice = step.clipped(to:today) { intervals.append(slice) }
            }
            timestamp = now
            down = d
            up = u
        }
        let kept = DateInterval(start:yesterday,end:today.end)
        // Coalesce only adjacent samples wholly within one quarter hour.
        // Keep cross-boundary samples intact for proportional allocation.
        var compact = [IntervalUsage]()
        for interval in intervals {
            guard let step = interval.clipped(to:kept) else { continue }
            if let prior = compact.last, prior.end == step.start,
               step.end <= bucketStart(prior.start,from:today.start).addingTimeInterval(quarterHour) {
                compact[compact.count-1] = IntervalUsage(start:prior.start,end:step.end,down:prior.down+step.down,up:prior.up+step.up)
            } else {
                compact.append(step)
            }
        }
        intervals = compact
        let segments = intervals.compactMap { $0.clipped(to:today) }
        let latest = timestamp.flatMap { $0 >= today.start ? $0 : nil } ?? now
        return DayUsage(day:today,intervals:segments,first:segments.first?.start ?? latest,last:latest,history:intervals)
    }
}

struct LedgerReceipt: Codable {
    let source: String
    let ledgerID: String
    let baseline: Date?
    let observed: Date
    let download, upload: Double
}

struct LedgerStore {
    let folder: URL
    static var host: Self { Self(folder:LocalStore.host.folder) }
    static var local: Self {
        Self(folder:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("PulseWidget",isDirectory:true))
    }
    func load() -> Ledger? { LocalStore(folder:folder).read("usage.plist",as:Ledger.self) }
    func save(_ ledger: Ledger) throws { try LocalStore(folder:folder).write(ledger,to:"usage.plist") }
    func refresh(fetch: () -> Sample?, now: () -> Date = Date.init, shared: LedgerStore? = nil) throws -> (Sample?,DayUsage) {
        try secureFolder(folder)
        let fd = open(folder.appendingPathComponent("usage.lock").path,O_CREAT|O_RDWR,0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        guard flock(fd,LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
        defer { flock(fd,LOCK_UN) }
        let main = shared?.load()
        var ledger = load() ?? Ledger()
        if shared != nil, main == nil, ledger.ledgerID == nil { ledger = Ledger(); ledger.ledgerID = UUID().uuidString }
        if let main, main.clearedAt != nil, ledger.ledgerID != main.ledgerID {
            try? FileManager.default.removeItem(at:folder.appendingPathComponent("usage.plist"))
        }
        if let main {
            // A different generation also covers the upgrade-day reset. Never
            // import a pre-3.1 widget ledger into the host's accounting.
            if ledger.ledgerID != main.ledgerID || (ledger.timestamp ?? .distantPast) < (main.timestamp ?? .distantPast) || main.running == true {
                ledger = main
            }
        }
        let sample = fetch(), date = now(), baseline = ledger.timestamp
        let day = ledger.update(sample,at:date)
        if main?.running != true { try save(ledger) }
        if shared != nil {
            let receipt = LedgerReceipt(source:main == nil ? "widget" : main?.running == true ? "main" : "widget-continuation",
                                        ledgerID:ledger.ledgerID ?? "legacy",baseline:baseline,observed:date,
                                        download:day.download,upload:day.upload)
            try LocalStore(folder:folder).write(receipt,to:"receipt.plist")
        }
        return (sample,day)
    }
}
