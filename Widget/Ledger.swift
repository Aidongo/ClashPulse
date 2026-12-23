import Foundation
import Darwin

private let quarterHour: TimeInterval = 15*60

private func bucketStart(_ date: Date, from midnight: Date) -> Date {
    midnight.addingTimeInterval(floor(date.timeIntervalSince(midnight)/quarterHour)*quarterHour)
}

struct IntervalUsage: Codable {
    let start, end: Date
    let bytes: Double
    var rate: Double { bytes / max(end.timeIntervalSince(start),0.001) }

    func clipped(to bounds: DateInterval) -> Self? {
        let a = max(start,bounds.start), b = min(end,bounds.end)
        guard b > a else { return nil }
        if a == start && b == end { return self }
        return Self(start:a,end:b,bytes:bytes*b.timeIntervalSince(a)/end.timeIntervalSince(start))
    }
}

struct DayUsage {
    let day: DateInterval
    let intervals: [IntervalUsage]
    let first: Date
    let last: Date
    var total: Double { intervals.reduce(0) { $0+$1.bytes } }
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

// The extension is the only writer. A single counter baseline is sufficient
// across launches; the segments contain no connection or identity fields.
struct Ledger: Codable {
    private(set) var timestamp: Date?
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
                let bytes = reset ? d+u : (d-down)+(u-up)
                let step = IntervalUsage(start:old,end:now,bytes:bytes)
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
                compact[compact.count-1] = IntervalUsage(start:prior.start,end:step.end,bytes:prior.bytes+step.bytes)
            } else {
                compact.append(step)
            }
        }
        intervals = compact
        let segments = intervals.compactMap { $0.clipped(to:today) }
        let latest = timestamp.flatMap { $0 >= today.start ? $0 : nil } ?? now
        return DayUsage(day:today,intervals:segments,first:segments.first?.start ?? latest,last:latest)
    }
}

struct LedgerStore {
    let folder: URL
    static var local: Self {
        Self(folder:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("PulseWidget",isDirectory:true))
    }
    // Lock before reading the kernel. Multiple widget sizes may ask for a
    // snapshot at the same time; an older observation must never replace a newer one.
    func refresh(fetch: () -> Sample?, now: () -> Date = Date.init) throws -> (Sample?,DayUsage) {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,
                                                attributes:[.posixPermissions:0o700])
        let fd = open(folder.appendingPathComponent("usage.lock").path,O_CREAT|O_RDWR,0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(fd) }
        guard flock(fd,LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
        defer { flock(fd,LOCK_UN) }
        let url = folder.appendingPathComponent("usage.plist")
        var ledger = (try? PropertyListDecoder().decode(Ledger.self,from:Data(contentsOf:url))) ?? Ledger()
        let sample = fetch()
        let day = ledger.update(sample,at:now())
        try PropertyListEncoder().encode(ledger).write(to:url,options:.atomic)
        return (sample,day)
    }
}
