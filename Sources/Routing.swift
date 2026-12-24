import Foundation
import Darwin

func normalizedIP(_ value: String) -> String? {
    guard value.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }), !value.utf8.contains(0), value == value.trimmingCharacters(in:.whitespacesAndNewlines) else { return nil }
    var bytes = in6_addr(), output = [CChar](repeating:0,count:Int(INET6_ADDRSTRLEN))
    for family in [AF_INET,AF_INET6] {
        if inet_pton(family,value,&bytes) == 1, inet_ntop(family,&bytes,&output,socklen_t(output.count)) != nil {
            return String(cString:output)
        }
    }
    return nil
}

enum Expectation: Codable, Equatable {
    case node(String), ip(String)
    var label: String { switch self { case .node(let n),.ip(let n): return n == direct ? "直连" : n } }
}

struct ActualExit: Codable, Hashable {
    var node: String
    var location: Location? = nil
    var region: String { node == direct ? direct : location?.region ?? "" }
    var key: String { node+"\0"+(location.flatMap { normalizedIP($0.ip) } ?? "") }
}

enum RouteStatus: String, Codable {
    case same, wrong, ipChanged, unverified, idle, unavailable, missing
}

struct RouteResult: Equatable {
    var status: RouteStatus
    var actual: [ActualExit] = []
    var wrong: [ActualExit] = []
    var since: Double?
    var alert: Bool { status == .wrong || (since != nil && status != .missing) }
    var highlighted:[ActualExit] { alert ? (wrong.isEmpty ? actual : wrong) : [] }
    var dim: Bool { !alert && (status == .idle || status == .unavailable) }
}

struct Measurement {
    let source: String
    let node: String
    let location: Location
    let time: Double
}

enum RouteJudge {
    static func judge(_ watch: Watch, actual: [ActualExit], online: Bool, nodes: Set<String>?) -> RouteResult {
        guard online else { return RouteResult(status:.unavailable) }
        if case .node(let node) = watch.expected, node != direct, let nodes, !nodes.contains(node) {
            return RouteResult(status:.missing,actual:actual)
        }
        let actual = actual.filter { !$0.node.hasPrefix("REJECT") }
        guard !actual.isEmpty else { return RouteResult(status:.idle) }
        guard let expected = watch.expected else { return RouteResult(status:.same,actual:actual) }
        let wrong = actual.filter { value in
            switch expected {
            case .node(let node): return value.node != node
            case .ip(let ip):
                if value.node == direct { return true }
                guard let found = value.location else { return false }
                return normalizedIP(found.ip) != normalizedIP(ip)
            }
        }
        if !wrong.isEmpty { return RouteResult(status:.wrong,actual:actual,wrong:wrong) }
        if case .ip = expected, actual.contains(where:{$0.location == nil}) {
            return RouteResult(status:.unverified,actual:actual)
        }
        if case .node = expected, let reference = watch.reference, !reference.isEmpty,
           actual.contains(where:{ value in value.location.map { !reference.contains($0) } ?? false }) {
            return RouteResult(status:.ipChanged,actual:actual)
        }
        return RouteResult(status:.same,actual:actual)
    }
}

// The first observation establishes a baseline. Idle and rejected connections
// never count as new activity; callers inject monotonic and calendar time.
struct FlowMeter {
    private var previous: [String:Pair]?
    mutating func update(_ rows: [Connection]?, excludingPorts: Set<Int> = []) -> [Connection] {
        guard let rows else { previous = nil; return [] }
        defer { previous = Dictionary(rows.map { ($0.id,Pair(down:$0.download,up:$0.upload)) },uniquingKeysWith:{ _,b in b }) }
        guard let old = previous else { return [] }
        return rows.filter { row in
            guard !row.isProbe, !row.node.hasPrefix("REJECT"),
                  !excludingPorts.contains(row.metadata.sourcePort?.value ?? 0) else { return false }
            let prior = old[row.id] ?? Pair()
            return row.download > prior.down || row.upload > prior.up
        }
    }
    mutating func reset() { previous = nil }
}

struct MinuteUse: Codable, Hashable {
    let day: Date
    let minute: Int
    let node: String
}

private struct NodeDay: Hashable { let day: Date; let node: String }
private struct NodeDayCount: Codable { let day: Date; let node: String; let minutes: Int }

struct NodeUsage: Codable {
    // Keep occupancy in memory; disk contains daily counts and only the current
    // minute's deduplication baseline, never a seven-day activity timeline.
    private(set) var minutes = Set<MinuteUse>()
    private var saved = [NodeDayCount]()
    private var currentMinute: Date?
    private var currentNodes = Set<String>()
    init() {}
    private enum CodingKeys: String, CodingKey { case counts,currentMinute,currentNodes,minutes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:CodingKeys.self)
        saved = try c.decodeIfPresent([NodeDayCount].self,forKey:.counts) ?? []
        currentMinute = try c.decodeIfPresent(Date.self,forKey:.currentMinute)
        currentNodes = try c.decodeIfPresent(Set<String>.self,forKey:.currentNodes) ?? []
        minutes = try c.decodeIfPresent(Set<MinuteUse>.self,forKey:.minutes) ?? []
    }
    private var counts: [NodeDay:Int] {
        var result = [NodeDay:Int]()
        for value in saved { result[NodeDay(day:value.day,node:value.node),default:0] += value.minutes }
        for use in minutes { result[NodeDay(day:use.day,node:use.node),default:0] += 1 }
        return result
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        var daily = [NodeDayCount]()
        for (key,count) in counts { daily.append(NodeDayCount(day:key.day,node:key.node,minutes:count)) }
        daily.sort { a,b in a.day == b.day ? a.node < b.node : a.day < b.day }
        try c.encode(daily,forKey:.counts)
        try c.encodeIfPresent(currentMinute,forKey:.currentMinute)
        try c.encode(currentNodes.sorted(),forKey:.currentNodes)
    }
    mutating func prune(at date: Date, calendar: Calendar) {
        let first = calendar.date(byAdding:.day,value:-6,to:calendar.startOfDay(for:date))!
        minutes = minutes.filter { $0.day >= first && $0.day <= date }
        saved = saved.filter { $0.day >= first && $0.day <= date }
        if let currentMinute, currentMinute < first { self.currentMinute = nil; currentNodes.removeAll() }
    }
    mutating func record(nodes: Set<String>, at date: Date, calendar: Calendar) {
        prune(at:date,calendar:calendar)
        guard !nodes.isEmpty else { return }
        let day = calendar.startOfDay(for:date)
        let bucket = Date(timeIntervalSince1970:floor(date.timeIntervalSince1970/60)*60)
        if currentMinute != bucket { currentMinute = bucket; currentNodes.removeAll() }
        for node in nodes where !node.hasPrefix("REJECT") && currentNodes.insert(node).inserted {
            minutes.insert(MinuteUse(day:day,minute:Int(date.timeIntervalSince(day)/60),node:node))
        }
    }
    var recommendation: (node:String,share:Double)? {
        let all = counts, total = all.values.reduce(0,+)
        guard Set(all.keys.map(\.day)).count >= 2, total >= 60 else { return nil }
        var nodes = [String:Int]()
        for (key,count) in all { nodes[key.node,default:0] += count }
        guard let best = nodes.sorted(by:{ $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }).first,
              Double(best.value)/Double(total) >= 0.8 else { return nil }
        return (best.key,Double(best.value)/Double(total))
    }
}

struct WrongRecord: Codable {
    var start: Date
    var end: Date?
    var expected: Expectation
    var actual: [ActualExit]
    var notifiedAt: Date?
    var notificationKey: String?
    var activeNotified: Bool?
    var lastActivity: Date?
    var correctSince: Date?
    var notificationTimes: [String:Date]?
    var directNotified: Bool?
}

struct RouteRecords: Codable {
    var usage = [String:NodeUsage]()
    var recent = [String:WrongRecord]()
    mutating func prune(at date: Date, calendar: Calendar) {
        let first = calendar.date(byAdding:.day,value:-7,to:date)!
        recent = recent.filter { ($0.value.end ?? $0.value.start) >= first }
        for key in usage.keys { usage[key]?.prune(at:date,calendar:calendar) }
        for key in recent.keys {
            let history = recent[key]?.notificationTimes?.filter { date.timeIntervalSince($0.value) < 1800 }
            recent[key]?.notificationTimes = history
        }
    }
}

struct RouteNotice {
    let id: Subject
    let token: String
    let name: String
    let expected: Expectation
    let result: RouteResult
    var reference: Location? = nil
}

struct ReminderState {
    var wrongSamples = [Double]()
    var key = ""
    var started: Double?
    var correctSince: Date?
    var lastActivity: Date?
    var directAnnounced = false
    var announced = false
    var previousNodes = Set<String>()
    var missingAnnounced = false
    var unknownAnnounced = [String:Double]()
    var pendingUnknown: (from:Set<String>,to:Set<String>)?
    var lastNotification = [String:Double]()
}

struct RouteMonitor {
    struct Archive {
        var result: RouteResult?
        var state: ReminderState?
        var queued: (Double,RouteNotice)?
        var usage: NodeUsage?
        var recent: WrongRecord?
    }
    private(set) var results = [Subject:RouteResult]()
    private var states = [Subject:ReminderState]()
    private var queued = [Subject:(Double,RouteNotice)]()
    private(set) var withdrawn = [String]()
    var records = RouteRecords()
    var graceUntil = -Double.infinity
    private(set) var incidentChanged = false
    var nextNoticeTime: Double? { queued.values.map { $0.0+10 }.min() }

    func archive(_ watch: Watch) -> Archive {
        Archive(result:results[watch.id],state:states[watch.id],queued:queued[watch.id],
                usage:records.usage[watch.linkToken],recent:records.recent[watch.linkToken])
    }
    mutating func restore(_ archive: Archive, to watch: Watch) {
        results[watch.id] = archive.result; states[watch.id] = archive.state
        if let (time,notice) = archive.queued {
            queued[watch.id] = (time,RouteNotice(id:watch.id,token:watch.linkToken,name:watch.title,expected:notice.expected,result:notice.result,reference:notice.reference))
        }
        records.usage[watch.linkToken] = archive.usage; records.recent[watch.linkToken] = archive.recent
    }
    mutating func migrate(_ old: Watch, to watch: Watch) {
        let saved = archive(old)
        remove(old); restore(saved,to:watch)
        withdrawn = withdrawn.filter { $0 != old.linkToken }
    }

    mutating func settle(at time: Double) {
        graceUntil = time+30
    }
    mutating func cancelPending(_ watch: Watch) {
        guard queued.removeValue(forKey:watch.id) != nil else { return }
        states[watch.id]?.announced = records.recent[watch.linkToken]?.activeNotified == true
        states[watch.id]?.directAnnounced = records.recent[watch.linkToken]?.directNotified == true
    }
    mutating func reset(_ watch: Watch, at date: Date) {
        if let recent = records.recent[watch.linkToken], recent.end == nil {
            records.recent[watch.linkToken]?.end = date
            records.recent[watch.linkToken]?.activeNotified = false
            records.recent[watch.linkToken]?.correctSince = nil
        }
        states[watch.id] = nil; results[watch.id] = nil; queued[watch.id] = nil
        withdrawn.append(watch.linkToken)
    }
    mutating func remove(_ watch: Watch) {
        states[watch.id] = nil; results[watch.id] = nil; queued[watch.id] = nil
        records.usage[watch.linkToken] = nil; records.recent[watch.linkToken] = nil
        withdrawn.append(watch.linkToken)
    }
    mutating func update(watches: [Watch], flows: [Connection], online: Bool, nodes: Set<String>?,
                         measurements: [Measurement], locations: [String:Location] = [:], time: Double, date: Date, calendar: Calendar) {
        withdrawn.removeAll(); incidentChanged = false
        records.prune(at:date,calendar:calendar)
        for watch in watches {
            if results[watch.id] == nil, let saved = watch.route {
                results[watch.id] = RouteResult(status:saved.status,actual:saved.actual,wrong:saved.wrong)
            }
            let active = flows.filter(watch.matches)
            let actual = Set(active.map { c in
                ActualExit(node:c.node,location:locations[c.id] ?? measurements.last(where:{$0.node == c.node && ($0.source == c.host)})?.location)
            }).sorted { $0.key < $1.key }
            if watch.isGroup || watch.expected != nil {
                records.usage[watch.linkToken,default:NodeUsage()].record(nodes:Set(actual.map(\.node)),at:date,calendar:calendar)
            }
            var result = RouteJudge.judge(watch,actual:actual,online:online,nodes:nodes)
            let priorNodes = watch.route?.actual.map(\.node) ?? []
            var state = states[watch.id] ?? ReminderState(previousNodes:Set(priorNodes.isEmpty ? watch.nodes ?? [] : priorNodes),missingAnnounced:watch.route?.status == .missing)
            state.lastNotification = state.lastNotification.filter { time-$0.value < 1800 }
            state.unknownAnnounced = state.unknownAnnounced.filter { time-$0.value < 7*86400 }
            if states[watch.id] == nil, let previous = records.recent[watch.linkToken] {
                state.lastActivity = previous.lastActivity ?? previous.notifiedAt ?? previous.start
                state.correctSince = previous.correctSince
                if previous.end == nil, previous.expected == watch.expected {
                    state.announced = previous.activeNotified == true
                    state.directAnnounced = previous.directNotified == true
                    state.started = time-max(0,date.timeIntervalSince(previous.start))
                }
                var history = previous.notificationTimes ?? [:]
                if history.isEmpty, let notified = previous.notifiedAt, let key = previous.notificationKey { history[key] = notified }
                for (key,notified) in history where date.timeIntervalSince(notified) < 1800 {
                    state.lastNotification[key] = time-max(0,date.timeIntervalSince(notified))
                }
            }
            let inactive = state.lastActivity.map { date.timeIntervalSince($0) > 1800 } ?? false
            let recovered = state.correctSince.map { date.timeIntervalSince($0) >= 120 } == true
            if state.started != nil && (inactive || recovered) {
                state.started = nil; state.announced = false; state.directAnnounced = false
                state.correctSince = nil; state.wrongSamples.removeAll()
                records.recent[watch.linkToken]?.end = date
                records.recent[watch.linkToken]?.activeNotified = false
                records.recent[watch.linkToken]?.correctSince = nil
                incidentChanged = true
                if recovered { withdrawn.append(contentsOf:watch.tokens) }
            }
            if !actual.isEmpty { state.lastActivity = date }
            if result.dim {
                result.actual = results[watch.id]?.actual ?? []
                if result.actual.isEmpty {
                    result.actual = (watch.nodes ?? []).compactMap { node in
                        if node == direct { return ActualExit(node:node) }
                        return watch.recorded(node).map { ActualExit(node:node,location:$0) }
                    }
                }
                result.wrong = results[watch.id]?.wrong ?? []
            }
            if result.status == .wrong {
                state.pendingUnknown = nil
                state.correctSince = nil
                let keys = Self.keys(result,expected:watch.expected)
                state.key = keys.sorted().joined(separator:"\n")
                if state.started == nil {
                    state.started = time
                    if let expected = watch.expected {
                        let previous = records.recent[watch.linkToken]
                        records.recent[watch.linkToken] = WrongRecord(start:date,end:nil,expected:expected,actual:result.wrong,
                            notifiedAt:previous?.notifiedAt,notificationKey:previous?.notificationKey,activeNotified:false,
                            notificationTimes:previous?.notificationTimes)
                        incidentChanged = true
                    }
                }
                state.wrongSamples = state.wrongSamples.filter { time-$0 <= 60 }
                if state.wrongSamples.last != time { state.wrongSamples.append(time) }
                result.since = state.started
                let isDirect = result.wrong.contains { $0.node == direct }
                let confirmed: Bool
                if case .ip = watch.expected, !isDirect {
                    confirmed = result.wrong.contains { wrong in
                        let probes = measurements.filter { $0.node == wrong.node && normalizedIP($0.location.ip) == wrong.location.flatMap { normalizedIP($0.ip) } && $0.time <= time && time-$0.time <= 600 }
                        return probes.contains { first in probes.contains { $0.time-first.time >= 30 } }
                    }
                } else { confirmed = state.wrongSamples.count >= 2 }
                records.recent[watch.linkToken]?.actual = result.wrong
                if confirmed, time >= graceUntil, !state.announced || (isDirect && !state.directAnnounced) {
                    let newExit = keys.contains { time-(state.lastNotification[$0] ?? -.infinity) >= 1800 }
                    if newExit { state.announced = enqueue(watch,result:result,time:time,date:date) || state.announced }
                    else { state.announced = true }
                    if isDirect && state.announced { state.directAnnounced = true }
                    records.recent[watch.linkToken]?.activeNotified = state.announced && queued[watch.id] == nil
                }
            } else if result.status == .same || result.status == .ipChanged {
                state.pendingUnknown = nil
                if state.started != nil && state.correctSince == nil { state.correctSince = date }
            } else {
                if result.status == .missing && !state.missingAnnounced {
                    state.missingAnnounced = enqueue(watch,result:result,time:time,date:date)
                }
                if result.status == .unverified {
                    let nodes = Set(actual.map(\.node)), key = nodes.sorted().joined(separator:"\n")
                    if !state.previousNodes.isEmpty, nodes != state.previousNodes {
                        if state.pendingUnknown?.from == nodes { state.pendingUnknown = nil }
                        else { state.pendingUnknown = (state.pendingUnknown?.from ?? state.previousNodes,nodes) }
                    }
                    if state.pendingUnknown?.to == nodes, state.unknownAnnounced[key] == nil, time >= graceUntil {
                        if enqueue(watch,result:result,time:time,date:date) {
                            state.unknownAnnounced[key] = time; state.pendingUnknown = nil
                        }
                    }
                }
            }
            if result.status != .missing { state.missingAnnounced = false }
            if !actual.isEmpty { state.previousNodes = Set(actual.map(\.node)) }
            records.recent[watch.linkToken]?.lastActivity = state.lastActivity
            records.recent[watch.linkToken]?.correctSince = state.correctSince
            // Keep incident presentation separate from judgment and notification timing.
            if let start = state.started, result.status != .missing {
                result.since = start
            }
            states[watch.id] = state
            results[watch.id] = result
        }
    }
    private static func keys(_ result: RouteResult, expected: Expectation?) -> Set<String> {
        Set(result.wrong.map { value in
            if case .node = expected { return value.node }
            return value.key
        })
    }
    private mutating func enqueue(_ watch: Watch, result: RouteResult, time: Double, date: Date) -> Bool {
        guard let expected = watch.expected, watch.reminders != false,
              watch.mutedUntil.map({ date >= $0 }) ?? true else { return false }
        queued[watch.id] = (queued[watch.id]?.0 ?? time,RouteNotice(id:watch.id,token:watch.linkToken,name:watch.title,expected:expected,result:result,reference:watch.baselineLocation))
        return true
    }
    mutating func takeNotices(at time: Double, date: Date, watches: [Watch]) -> [RouteNotice] {
        guard let first = queued.values.map(\.0).min(), time-first >= 10 else { return [] }
        let ready = queued.filter { $0.value.0-first <= 10 }
        defer { for key in ready.keys { queued[key] = nil } }
        return ready.values.sorted { $0.1.token < $1.1.token }.compactMap { _,notice in
            guard let watch = watches.first(where:{$0.id == notice.id}), watch.reminders != false,
                  watch.mutedUntil.map({ date >= $0 }) ?? true,
                  watch.expected == notice.expected else {
                states[notice.id]?.announced = false
                return nil
            }
            let keys = Self.keys(notice.result,expected:notice.expected)
            for key in keys {
                states[notice.id]?.lastNotification[key] = time
                if records.recent[notice.token]?.notificationTimes == nil { records.recent[notice.token]?.notificationTimes = [:] }
                records.recent[notice.token]?.notificationTimes?[key] = date
            }
            records.recent[notice.token]?.notifiedAt = date
            records.recent[notice.token]?.notificationKey = keys.sorted().joined(separator:"\n")
            records.recent[notice.token]?.activeNotified = states[notice.id]?.started != nil
            records.recent[notice.token]?.directNotified = states[notice.id]?.directAnnounced
            return notice
        }
    }
}

struct SamplingPolicy: Equatable {
    let connections: Double
    let probes: Double?
    static func current(dashboard: Bool, panel: Bool, groups: Bool, reduced: Bool, sleeping: Bool) -> Self? {
        if sleeping { return nil }
        if dashboard || panel { return Self(connections:2,probes:300) }
        if !groups { return Self(connections:300,probes:nil) }
        return Self(connections:reduced ? 30 : 10,probes:reduced ? 900 : 300)
    }
}

enum LoginState { case enabled, requiresApproval, notRegistered, notFound }
enum LoginAction { case none, register, settings }
enum LoginPolicy {
    static func action(wanted: Bool, status: LoginState, userClick: Bool = false) -> LoginAction {
        guard wanted else { return .none }
        switch status {
        case .enabled: return .none
        case .requiresApproval: return userClick ? .settings : .none
        case .notFound,.notRegistered: return .register
        }
    }
}
enum NoticePermission { case notDetermined, denied, authorized }
enum NoticePolicy {
    static func request(firstSetting: Bool, status: NoticePermission) -> Bool { firstSetting && status == .notDetermined }
    static func send(status: NoticePermission) -> Bool { status == .authorized }
}

// IP rechecks prefer another authorized source, then fall back to the source
// that actually reached this node. Failed attempts are spaced by 30 seconds.
struct IPVerification {
    private struct Attempt {
        var seed: Measurement
        var last: Double?
        var failures = 0
        var excluded = Set<String>()
        var pending: String?
        var complete = false
    }
    private var attempts = [String:Attempt]()
    mutating func next(_ first: Measurement, choices: [String], at time: Double) -> String? {
        attempts = attempts.filter { time-$0.value.seed.time <= 900 }
        if attempts[first.node]?.seed.location != first.location || attempts[first.node]?.seed.time != first.time {
            attempts[first.node] = Attempt(seed:first)
        }
        let state = attempts[first.node]!
        guard !state.complete, state.pending == nil, time-first.time >= 30,
              time-(state.last ?? -.infinity) >= (state.failures >= 3 ? 300 : 30) else { return nil }
        return choices.first { $0 != first.source && !state.excluded.contains($0) } ?? first.source
    }
    mutating func start(node: String, source: String, at time: Double) {
        attempts[node]?.pending = source; attempts[node]?.last = time
    }
    mutating func finish(source: String, node measuredNode: String?, location: Location?, at time: Double) {
        for node in attempts.keys {
            guard var state = attempts[node], time-state.seed.time >= 30,
                  state.pending == source || (state.pending == nil && (state.seed.source == source || state.excluded.contains(source))) else { continue }
            state.pending = nil
            if measuredNode == node, let location, normalizedIP(location.ip) == normalizedIP(state.seed.location.ip) {
                state.complete = true; state.failures = 0
            } else {
                state.failures += 1; state.last = time
                if source != state.seed.source { state.excluded.insert(source) }
            }
            attempts[node] = state
        }
    }
}
