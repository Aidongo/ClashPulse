import SwiftUI

struct Candidate: Identifiable {
    let id: Subject
    let node: String?
}

struct FocusExit {
    let label, help: String
    var region = ""

    init(_ results: [Exit], grouped: Bool) {
        let fallback = results.contains(.pending) ? Exit.pending : results.first ?? .empty
        let locations = results.compactMap(\.location)
        let count = Set(locations.map(\.ip)).count
        help = results.map(\.help).joined(separator:"\n")
        if count > 1 {
            label = "\(count) 个出口"
        } else if let first = locations.first {
            label = first.ip
            if grouped {
                let regions = Set(locations.map(\.region).filter { !$0.isEmpty })
                if regions.count == 1 { region = regions.first! }
            }
        } else {
            label = fallback.label
        }
    }
}

@MainActor final class Monitor: ObservableObject {
    @Published var traffic = Traffic()
    @Published var focus: Focus?
    @Published var details = false
    @Published var adding = false
    @Published var search = ""
    @Published var cursor = 0
    @Published var expanded: Line?
    @Published var watches: [Watch]
    @Published var detection: Detection
    var evidence: Evidence {
        get { detection.evidence }
        set { detection.evidence = newValue }
    }
    var queue: ProbeQueue {
        get { detection.queue }
        set { detection.queue = newValue }
    }
    @Published var delays = [String:Int]()
    @Published var testing = Set<String>()
    @Published var saveFailed = false
    private let file: WatchFile?
    private var timer: Timer?
    private var polling = false
    private var ports = [Int:Double]()
    @Published private(set) var timeCursor: Double?
    @Published private(set) var preview: Focus?
    private(set) var frozen: [String]?
    var selectedPoint: Point? {
        if let timeCursor { return traffic.history.points.first { $0.time == timeCursor } }
        return traffic.current
    }
    var timeLabel: String {
        guard let timeCursor else { return "现在" }
        let age = max(0,Int((traffic.now-timeCursor).rounded()))
        return age < 60 ? "\(age) 秒前" : "\(age/60) 分 \(age%60) 秒前"
    }
    func inspect(_ time: Double?) {
        guard timeCursor != time else { return }
        preview = nil
        frozen = time == nil ? nil : frozen ?? traffic.order
        timeCursor = time
    }
    func stepTime(_ direction: Int) {
        let points = traffic.history.points
        guard !points.isEmpty, traffic.online else { return }
        let index = timeCursor.flatMap { time in points.firstIndex { $0.time == time } } ?? points.count-1
        let next = max(0,index+direction)
        inspect(next >= points.count-1 ? nil : points[next].time)
    }
    func previewNode(_ key: Focus?, entering: Bool) {
        if entering {
            guard traffic.online, focus == nil else { return }
            inspect(nil)
            frozen = frozen ?? traffic.order
            preview = key
        } else if preview == key {
            preview = nil
            if timeCursor == nil { frozen = nil }
        }
    }
    func resetInspection() {
        inspect(nil)
        preview = nil
        frozen = nil
    }
    private let delayQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 4
        return queue
    }()
    private var firstIndex: IdentityResolver?
    private let source: () -> Sample?
    private let live: Bool

    private let probe: ((String) -> Finding)?
    init(file: WatchFile? = nil, source: (() -> Sample?)? = nil, initial: String? = nil,
         probe: ((String) -> Finding)? = nil) {
        self.probe = probe
        detection = Detection(initial:initial.flatMap(domain))
        self.file = file
        watches = file?.load() ?? []
        if let source { self.source = source }
        else {
            let resolver = IdentityResolver()
            firstIndex = resolver
            self.source = { (try? Sample.fetch()).map { resolver.enrich($0,waitForApps:false) } }
        }
        live = source == nil
    }
    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval:2,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
        poll()
    }
    func stop() {
        timer?.invalidate()
        timer = nil
        traffic = Traffic()
        detection = Detection(initial:detection.initial)
        expanded = nil
    }
    private func poll() {
        guard !polling else { return }
        polling = true
        let source = self.source, live = self.live
        DispatchQueue.global(qos:.utility).async {
            let sample = source()
            let now = uptime()
            let hits = live && sample != nil ? try? Buffer().decode(Rules.self,read_rules).hits : nil
            DispatchQueue.main.async {
                self.polling = false
                guard self.timer != nil else { return }
                if live && sample != nil { self.traffic.hits(hits) }
                self.accept(sample,time:now)
            }
        }
    }

    func accept(_ sample: Sample?, time: Double) {
        ports = ports.filter { time-$0.value < 8 }
        traffic.sample(sample,time:time,ports:Set(ports.keys))
        if timeCursor != nil && selectedPoint == nil { inspect(nil) }
        if preview == nil, timeCursor == nil { frozen = nil }
        guard traffic.online else {
            resetInspection()
            focus = nil
            return
        }
        if let resolver = firstIndex {
            firstIndex = nil
            resolver.whenReady { [weak self] in self?.refreshIcons(resolver) }
        }
        if let expanded, !traffic.rows.contains(where:{$0.id == expanded.id}),
           !traffic.closed.contains(where:{$0.id == expanded.id}) { self.expanded = nil }
        drain()
        remember()
    }
    private func refreshIcons(_ resolver: IdentityResolver) {
        guard timer != nil else { return }
        let original = traffic.rows+traffic.closed
        DispatchQueue.global(qos:.utility).async {
            let sample = Sample(downloadTotal:0,uploadTotal:0,connections:original.map(\.connection))
            let resolved = resolver.enrich(sample).rows
            DispatchQueue.main.async {
                guard self.timer != nil else { return }
                var replacements = [String:String]()
                var icons = self.traffic.icons
                for (row,c) in zip(original,resolved) {
                    guard let path = c.appPath, path.hasSuffix(".app") else { continue }
                    replacements[row.id] = path
                    icons[row.connection.process] = path
                }
                self.traffic.icons = icons
                func replace(_ rows: [Line]) -> [Line] {
                    rows.map { row in
                        guard let path = replacements[row.id] else { return row }
                        var c = row.connection
                        c.resolvedIcon = path
                        return Line(connection:c,speed:row.speed,age:row.age)
                    }
                }
                self.traffic.rows = replace(self.traffic.rows)
                self.traffic.closed = replace(self.traffic.closed)
            }
        }
    }
    @Published var batchSize = 0
    func testDelays(request: @escaping (String) -> Int = { name in
        guard !name.utf8.contains(0) else { return 0 }
        let result = try? Buffer().decode(Delay.self) { ctx,cb in read_delay(name,ctx,cb) }
        return result?.delay ?? 0
    }) {
        guard traffic.online, testing.isEmpty, !traffic.activeNodes.isEmpty else { return }
        testing = traffic.activeNodes
        batchSize = testing.count
        for name in testing {
            delayQueue.addOperation {
                let delay = request(name)
                DispatchQueue.main.async {
                    self.testing.remove(name)
                    self.delays[name] = delay
                }
            }
        }
    }
    func delayText(_ name: String) -> String {
        if testing.contains(name) { return "…" }
        guard let d = delays[name] else { return "" }
        return d > 0 ? "\(d) ms" : "超时"
    }

    func delayText(_ group: NodeGroup) -> String {
        guard group.other else { return delayText(group.names[0]) }
        let tested = group.names.compactMap { delays[$0] }
        if !testing.isDisjoint(with:group.names) { return "…" }
        if tested.contains(0) { return "超时" }
        guard let fastest = tested.min() else { return "" }
        return "≥\(fastest) ms"
    }
    func nodes(_ id: Subject) -> Set<String> {
        Set(traffic.rows.compactMap { id.matches($0.connection) ? $0.connection.node : nil })
    }
    func exits(_ id: Subject) -> [(String,Exit)] {
        let keys = nodes(id).sorted()
        if keys.isEmpty {
            if let host = id.host, queue.busy(host), !detection.quietDormant.contains(host) { return [("",.pending)] }
            if let host = id.host, let route = evidence.hosts[host]?.route {
                let own = evidence.resolve(host,node:route.node)
                if own == .local || own.location != nil { return [(route.node,own)] }
            }
            let last = watches.first { $0.id == id }?.previous ?? [.empty]
            return last.map { ("",$0) }
        }
        return keys.map { node in
            (node,detection.checking(node,id.host,watch:id) ? .pending : evidence.resolve(id.host,node:node))
        }
    }
    var inactiveRoute: Route? {
        guard case .item(.host(let host)) = focus, nodes(.host(host)).isEmpty else { return nil }
        return evidence.hosts[host]?.route
    }
    func focusExit(_ rows: [Line], grouped: Bool) -> FocusExit {
        let own: String?
        if case .item(.host(let h)) = focus { own = h } else { own = nil }
        let keys = Set(rows.map(\.connection.node))
        if keys.isEmpty, let node = inactiveRoute?.node {
            return FocusExit([evidence.resolve(own,node:node)],grouped:grouped)
        }
        return FocusExit(keys.sorted().map { exit(host:own,node:$0) },grouped:grouped)
    }
    func exit(host: String?, node: String) -> Exit {
        detection.checking(node,host) ? .pending : evidence.resolve(host,node:node)
    }
    func expand(_ row: Line?) {
        expanded = row
        drain()
    }
    func recheck(_ id: Subject) {
        guard contains(id) else { return }
        detection.reset(nodes:nodes(id),host:id.host)
        drain()
    }
    var sources: SourcesForProbe {
        SourcesForProbe(rows:traffic.rows,watches:watches,focus:focus,detail:expanded)
    }
    private func drain() {
        guard timer != nil, traffic.online, live || probe != nil else { return }
        let custom = probe
        let jobs = detection.take(sources,at:uptime())
        for host in jobs {
            DispatchQueue.global(qos:.utility).async {
                let result = custom?(host) ?? Probe(host) { port in
                    DispatchQueue.main.async { self.ports[port] = uptime() }
                }.run()
                DispatchQueue.main.async {
                    guard self.timer != nil else { return }
                    self.detection.finish(host,result:result)
                    self.drain()
                    self.remember()
                }
            }
        }
    }

    private func save() {
        do { try file?.save(watches); saveFailed = false }
        catch { saveFailed = true }
    }
    private func remember() {
        var changed = false
        for i in watches.indices {
            var watch = watches[i]
            let results = exits(watch.id)
            if !nodes(watch.id).isEmpty || watch.id.host.flatMap({ evidence.hosts[$0] }) != nil {
                watch.record(results)
            }
            if watch.last != watches[i].last || watch.nodes != watches[i].nodes {
                watches[i] = watch
                changed = true
            }
        }
        if changed { save() }
    }
    func select(_ key: Focus, acknowledge: Bool = false) {
        guard traffic.online else { return }
        resetInspection()
        focus = focus == key ? nil : key
        drain()
        if acknowledge, case .item(let id) = key, let i = watches.firstIndex(where:{$0.id == id}) {
            watches[i].change = nil
            save()
        }
    }
    func toggleDetails() {
        resetInspection()
        adding = false
        focus = nil
        expand(nil)
        details.toggle()
    }
    func escape() {
        if adding { adding = false }
        else if details { toggleDetails() }
        else if timeCursor != nil || preview != nil { resetInspection() }
        else { focus = nil }
    }
    func showAdd() { resetInspection(); search = ""; cursor = 0; adding = true }
    func contains(_ id: Subject) -> Bool { watches.contains { $0.id == id } }
    func add(_ id: Subject) {
        guard !contains(id), id.host == nil || domain(id.name) == id.name else { return }
        watches.append(Watch(id:id))
        adding = false
        save()
        drain()
        remember()
    }
    func remove(_ id: Subject) {
        if focus == .item(id) { focus = nil }
        watches.removeAll { $0.id == id }
        save()
        drain()
    }
    var candidates: [Candidate] {
        var result = [Candidate]()
        var seen = Set<Subject>()
        let q = search.trimmingCharacters(in:.whitespacesAndNewlines)
        if let exact = domain(q) {
            let id = Subject.host(exact)
            seen.insert(id)
            result.append(Candidate(id:id,node:nodes(id).sorted().first))
        }
        for row in traffic.rows+traffic.closed {
            let c = row.connection
            for id in [Subject.host(c.host),.app(c.process)] {
                guard (q.isEmpty || id.name.localizedCaseInsensitiveContains(q) || traffic.title(id).localizedCaseInsensitiveContains(q)), seen.insert(id).inserted,
                      id.host == nil || domain(id.name) != nil else { continue }
                result.append(Candidate(id:id,node:c.node))
            }
        }
        return result.filter { !contains($0.id) } + result.filter { contains($0.id) }
    }
    func move(_ step: Int) { cursor = max(0,min(candidates.count-1,cursor+step)) }
    func submit() {
        let options = candidates
        if options.indices.contains(cursor) { add(options[cursor].id) }
    }
}

extension Monitor {
    func handle(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) { return false }
        if (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        if event.keyCode == 53 { escape(); return true }
        if !adding && !details && (event.keyCode == 123 || event.keyCode == 124) {
            stepTime(event.keyCode == 123 ? -1 : 1)
            return true
        }
        guard adding else { return false }
        switch event.keyCode {
        case 125: move(1)
        case 126: move(-1)
        case 36,76: submit()
        default: return false
        }
        return true
    }
}
