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
    @Published var rate = Pair()
    @Published var focus: Focus?
    @Published var details = false
    @Published var detailTab = DetailTab.active
    #if INTERACTION
    var previewMember:Subject?
    #endif
    var stream: RejectionStream?
    private var ruleBaseline: [String:Int]?
    private(set) var ruleRows = [Rejection]()
    func receiveRules(_ rules:Rules?) {
        traffic.hits(rules?.hits)
        guard let counts = rules?.counters else { ruleRows = []; return }
        if ruleBaseline == nil || counts.contains(where: { $0.value < (ruleBaseline?[$0.key] ?? 0) }) { ruleBaseline = counts }
        var merged = [String:Int]()
        for (rule,count) in counts {
            let delta = count-(ruleBaseline?[rule] ?? 0)
            if delta > 0 { merged[Rejection.ruleName(rule),default:0] += delta }
        }
        ruleRows = merged.map { rule,delta in
            return Rejection(id:.init(app:"",target:"—",rule:rule),count:delta,latest:nil)
        }
    }
    @Published var page = WatchPage.apps
    var pageDirection = 0
    var editingName: (id:Subject,text:String)?
    @Published var removal: RemovedWatch?
    var removalTask: DispatchWorkItem?
    var returnTask: Task<Void,Never>?
    struct SearchPosition {
        let query:String
        let cursor:Int
        let offset:CGFloat
    }
    var savedSearch = [WatchPage:SearchPosition]()
    weak var searchList:NSScrollView?
    var candidateOrder = [Subject]()
    @Published var search = "" { didSet { if search != oldValue { cursor = 0; freezeCandidates() } } }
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
    let file: WatchFile?
    let store: LocalStore?
    let system: SystemServices
    var ledger: Ledger
    @Published var day: DayUsage
    @Published var routing = RouteMonitor()
    @Published var inputError = ""
    var dashboard = true, panel = false, sleeping = false, reduced = false
    var catalog: Set<String>?
    var onChange: (() -> Void)?
    var refreshWidgets: (() -> Void)?
    private var flowMeter = FlowMeter()
    private var lastCounters: Pair?
    private var disconnected = false
    private var measurements = [Measurement]()
    var activeWatches = Set<Subject>()
    private var sampleInterval = 2.0
    var catalogAt = -Double.infinity
    private var started = false
    private(set) var pollCount = 0
    private(set) var probeCount = 0
    private var verification = IPVerification()
    private(set) var writes = WriteGate()
    var detailWatch: Watch? {
        pageWatch
    }
    var hasGroups: Bool { watches.contains { $0.isGroup || $0.expected != nil } }
    var policy: SamplingPolicy? {
        SamplingPolicy.current(dashboard:dashboard,panel:panel,groups:hasGroups,reduced:reduced,sleeping:sleeping)
    }
    private var timer: Timer?
    private var noticeTimer: Timer?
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
    let live: Bool

    private let probe: ((String) -> Finding)?
    init(file: WatchFile? = nil, source: (() -> Sample?)? = nil, initial: String? = nil,
         probe: ((String) -> Finding)? = nil, systemEffects: Bool = true) {
        let store = file.map { LocalStore(folder:$0.url.deletingLastPathComponent()) }
        self.store = store
        system = SystemServices(store:store,effects:systemEffects && source == nil)
        let previousLedger = store?.read("usage.plist",as:Ledger.self)
        var ledger = previousLedger ?? Ledger()
        if ledger.ledgerID == nil { ledger = Ledger(); ledger.ledgerID = UUID().uuidString }
        ledger.running = true
        self.ledger = ledger
        day = ledger.update(nil,at:Date())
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
        if live { stream = RejectionStream() }
        #if PERFORMANCE && LOG_FIXTURE
        stream = RejectionStream()
        #endif
        if let previousLedger { try? writes.seed(previousLedger,name:"usage.plist") }
        if let records = store?.read("records.plist",as:RouteRecords.self) {
            routing.records = records; try? writes.seed(records,name:"records.plist")
        }
        if let file, FileManager.default.fileExists(atPath:file.url.path) { try? writes.seed(watches,name:file.url.lastPathComponent) }
    }
    func start() {
        guard !started else { return }
        started = true
        reschedule()
    }
    func reschedule() {
        stream?.setOpen(started && dashboard && !sleeping)
        timer?.invalidate(); timer = nil
        guard started, let policy else {
            noticeTimer?.invalidate(); noticeTimer = nil
            if sleeping { persist(time:uptime(),immediate:true) }
            return
        }
        sampleInterval = policy.connections
        let timer = Timer(timeInterval:sampleInterval,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = min(30,sampleInterval*0.2)
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
        poll()
    }
    func surface(dashboard: Bool, panel: Bool) {
        let closing = self.dashboard && !dashboard
        let opening = !self.dashboard && dashboard
        self.dashboard = dashboard; self.panel = panel
        if closing || opening { traffic = Traffic(); rate = Pair(); resetInspection() }
        if closing { ruleRows = []; ruleBaseline = nil; navigate(.apps); savedSearch = [:]; persist(time:uptime(),immediate:true); expanded = nil; details = false }
        reschedule()
    }
    func settle() { routing.settle(at:uptime()); flowMeter.reset(); traffic.resume() }
    func stop() {
        stream?.setOpen(false); ruleRows = []; ruleBaseline = nil; savedSearch = [:]
        started = false; timer?.invalidate(); timer = nil
        noticeTimer?.invalidate(); noticeTimer = nil
        traffic = Traffic(); detection = Detection(initial:detection.initial); expanded = nil
        ledger.running = false
        persist(time:uptime(),immediate:true)
    }
    private func poll() {
        guard !polling else { return }
        polling = true
        let source = self.source, live = self.live, visible = self.dashboard
        let needsCatalog = (hasGroups || page != .apps) && uptime()-catalogAt >= 300
        DispatchQueue.global(qos:.utility).async {
            let sample = source()
            let now = uptime(), date = Date()
            let hits = live && visible && sample != nil ? try? Buffer().decode(Rules.self,read_rules) : nil
            let catalog = live && needsCatalog && sample != nil ? try? Buffer().decode(ProxyCatalog.self,read_proxies).names : nil
            DispatchQueue.main.async {
                self.polling = false
                self.pollCount += 1
                guard self.timer != nil else { return }
                if live && visible && self.dashboard && sample != nil { self.receiveRules(hits) }
                if let catalog { self.catalog = catalog; self.catalogAt = now }
                self.accept(sample,time:now,date:date)
            }
        }
    }

    func accept(_ sample: Sample?, time: Double, date: Date = Date()) {
        var sample = sample
        var critical = false
        let priorDay = day.day.start
        let hadBaseline = ledger.timestamp != nil
        if let current = sample {
            if disconnected { routing.settle(at:time); flowMeter.reset(); disconnected = false }
            if let last = lastCounters, current.downloadTotal < last.down || current.uploadTotal < last.up {
                routing.settle(at:time); flowMeter.reset(); critical = true
            }
            lastCounters = Pair(down:current.downloadTotal,up:current.uploadTotal)
            sample?.connections = current.rows.map { c in
                var c = c
                c.groupIDs = Set(watches.filter { $0.isGroup && $0.matches(c) }.map(\.id.name))
                return c
            }
        } else if lastCounters != nil { disconnected = true }
        day = ledger.update(sample,at:date)
        critical = critical || day.day.start != priorDay || (!hadBaseline && ledger.timestamp != nil)
        ports = ports.filter { time-$0.value < 8 }
        let flows = flowMeter.update(sample?.rows,excludingPorts:Set(ports.keys))
        activeWatches = Set(watches.filter { watch in flows.contains(where:watch.matches) }.map(\.id))
        traffic.groupNames = Dictionary(watches.filter(\.isGroup).map { ($0.id.name,$0.title) },uniquingKeysWith:{ _,b in b })
        if dashboard || panel || hasGroups { traffic.sample(sample,time:time,date:date,ports:Set(ports.keys)) }
        else { traffic.online = sample != nil; traffic.now = time }
        if page.isSearch { freezeCandidates(keepingOrder:true) }
        rate = traffic.current?.total ?? Pair()
        critical = evaluate(flows:flows,time:time,date:date) || critical
        if !dashboard { traffic.history = History(); traffic.closed = []; traffic.apps = [:] }
        if timeCursor != nil && selectedPoint == nil { inspect(nil) }
        if preview == nil, timeCursor == nil { frozen = nil }
        guard traffic.online else {
            resetInspection()
            if page.target == nil { focus = nil }
            persist(time:time,immediate:critical)
            onChange?()
            return
        }
        if let resolver = firstIndex {
            firstIndex = nil
            resolver.whenReady { [weak self] in self?.refreshIcons(resolver) }
        }
        if let expanded, !traffic.rows.contains(where:{$0.id == expanded.id}),
           !traffic.closed.contains(where:{$0.id == expanded.id}) { self.expanded = nil }
        drain()
        remember(time:time)
        persist(time:time,immediate:critical)
        onChange?()
    }
    private func evaluate(flows: [Connection], time: Double, date: Date) -> Bool {
        measurements = measurements.filter { time-$0.time < 600 }
        let locations = Dictionary(flows.compactMap { c -> (String,Location)? in
            evidence.resolve(c.host,node:c.node).location.map { (c.id,$0) }
        },uniquingKeysWith:{ _,b in b })
        let old = routing.results
        routing.update(watches:watches,flows:flows,online:traffic.online,nodes:catalog,measurements:measurements,
                       locations:locations,time:time,date:date,calendar:.current)
        // A disconnected or reset sample adds no point. Never recolor the previous one.
        if traffic.history.points.last?.time == time {
            let index = traffic.history.points.count-1
            let active = Set(routing.results.filter { $0.value.alert }.map(\.key))
            traffic.history.points[index].wrong = active
            for watch in watches where active.contains(watch.id) {
                traffic.history.points[index].incidentStarts[watch.id] = routing.records.recent[watch.linkToken]?.start
            }
        }
        system.withdraw(routing.withdrawn)
        let notices = routing.takeNotices(at:time,date:date,watches:watches)
        system.send(notices)
        scheduleNotice(time:uptime())
        if old != routing.results { onChange?() }
        return routing.incidentChanged || !notices.isEmpty
    }
    func scheduleNotice(time: Double) {
        guard started, !sleeping, noticeTimer == nil, let due = routing.nextNoticeTime else { return }
        let timer = Timer(timeInterval:max(0.05,due-time),repeats:false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.noticeTimer = nil
                let notices = self.routing.takeNotices(at:uptime(),date:Date(),watches:self.watches)
                self.system.send(notices)
                self.scheduleNotice(time:uptime())
                self.persist(time:uptime(),immediate:!notices.isEmpty)
            }
        }
        timer.tolerance = 0.5
        noticeTimer = timer
        RunLoop.main.add(timer,forMode:.common)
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
        let visible = dashboard || panel
        let allowed = visible ? watches : watches.filter { $0.expected != nil && activeWatches.contains($0.id) }
        return SourcesForProbe(rows:traffic.rows,watches:allowed,focus:visible ? focus : nil,detail:visible ? expanded : nil)
    }
    func drain() {
        guard timer != nil, traffic.online, live || probe != nil else { return }
        let custom = probe
        guard policy?.probes != nil else { return }
        detection.interval = policy?.probes ?? 300
        let now = uptime()
        var jobs = detection.take(sources,at:now,allowInitial:dashboard || panel || !sources.targets.isEmpty)
        for watch in watches {
            guard case .ip = watch.expected, let result = routing.results[watch.id], result.status == .wrong else { continue }
            for wrong in result.wrong where wrong.node != direct {
                guard let first = measurements.first(where:{$0.node == wrong.node && $0.location.ip == wrong.location?.ip}),
                      let second = verification.next(first,choices:sources.choices(wrong.node)+[Detection.publicTraceHost],at:now) else { continue }
                detection.queue.enqueue(second)
                let rechecks = detection.queue.take(at:now,allowed:[second])
                if rechecks.contains(second) || jobs.contains(second) { verification.start(node:wrong.node,source:second,at:now) }
                jobs += rechecks
            }
        }
        for host in jobs {
            probeCount += 1
            DispatchQueue.global(qos:.utility).async {
                let result = custom?(host) ?? Probe(host) { port in
                    DispatchQueue.main.async { self.ports[port] = uptime() }
                }.run()
                DispatchQueue.main.async {
                    guard self.started else { return }
                    self.detection.finish(host,result:result)
                    self.verification.finish(source:host,node:result.route?.node,location:result.location,at:uptime())
                    if let location = result.location, let node = result.route?.node {
                        self.measurements.append(Measurement(source:host,node:node,location:location,time:uptime()))
                    }
                    guard self.timer != nil else { return }
                    self.drain()
                    self.remember()
                }
            }
        }
    }

    func persist(time: Double, immediate: Bool) {
        guard let store else { return }
        do {
            try writes.flush(ledger,name:"usage.plist",time:time,immediate:immediate) { try store.write($0,to:"usage.plist") }
            try writes.flush(routing.records,name:"records.plist",time:time,immediate:immediate) { try store.write($0,to:"records.plist") }
            let name = file!.url.lastPathComponent
            let previous = writes.counts[name]
            try writes.flush(watches,name:name,time:time,immediate:immediate) { try store.write($0,to:name) }
            saveFailed = false
            if writes.counts[name] != previous { refreshWidgets?() }
        } catch { saveFailed = true }
    }
    func save(immediate: Bool = true, time: Double = uptime()) {
        persist(time:time,immediate:immediate)
    }
    func remember(time: Double = uptime()) {
        var changed = false
        for i in watches.indices {
            var watch = watches[i]
            let results = exits(watch.id)
            if !nodes(watch.id).isEmpty || watch.id.host.flatMap({ evidence.hosts[$0] }) != nil {
                watch.record(results)
            }
            if case .node = watch.expected, (watch.reference ?? []).isEmpty {
                let known = results.compactMap { $0.1.location }
                if !known.isEmpty { watch.reference = known }
            }
            if let result = routing.results[watch.id] {
                watch.route = SavedRoute(status:result.status,actual:result.actual,wrong:result.wrong)
            }
            if watch.last != watches[i].last || watch.nodes != watches[i].nodes || watch.route != watches[i].route || watch.reference != watches[i].reference {
                watches[i] = watch
                changed = true
            }
        }
        if changed { save(immediate:false,time:time) }
    }
    func select(_ key: Focus, acknowledge: Bool = false) {
        guard traffic.online || acknowledge else { return }
        resetInspection()
        if acknowledge, case .item(let id) = key, contains(id) {
            navigate(page.target == id ? .apps : .item(id))
        } else {
            let next = focus == key ? nil : key
            navigate(.apps)
            focus = next
        }
        drain()
        if acknowledge, case .item(let id) = key, let i = watches.firstIndex(where:{$0.id == id}) {
            watches[i].change = nil
            if watches[i].expected != nil, routing.results[id]?.status == .ipChanged {
                watches[i].reference = routing.results[id]?.actual.compactMap(\.location)
            }
            save()
        }
    }
    func toggleDetails(_ tab:DetailTab = .active) {
        detailTab = tab
        resetInspection()
        navigate(.apps)
        focus = nil
        expand(nil)
        details.toggle()
    }
    func escape() {
        if details { toggleDetails() }
        else if page != .apps { navigate(page.parent) }
        else if timeCursor != nil || preview != nil { resetInspection() }
        else { focus = nil }
    }
    func contains(_ id: Subject) -> Bool { watches.contains { $0.id == id } }
    var candidates: [Candidate] {
        var firstNode = [Subject:String]()
        for row in traffic.rows {
            let c = row.connection
            for id in [Subject.app(c.process),.host(c.host)] where firstNode[id] == nil { firstNode[id] = c.node }
            if firstNode[Self.gptID] == nil && Self.gptMembers.contains(where:{ $0.matches(c) || $0.host.map { c.host.hasSuffix("."+$0) } == true }) {
                firstNode[Self.gptID] = c.node
            }
        }
        return candidateOrder.map { Candidate(id:$0,node:firstNode[$0]) }
    }
    func move(_ step: Int) {
        let count = baselineOptions?.count ?? candidateOrder.count
        cursor = max(0,min(count-1,cursor+step))
    }
    func submit() {
        if let options = baselineOptions,let id = page.target {
            if options.indices.contains(cursor) { setBaseline(options[cursor].value,for:id) }
            return
        }
        let options = candidates
        if options.indices.contains(cursor) { chooseCandidate(options[cursor].id) }
    }

}

extension Monitor {
    func handle(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            if !details && event.charactersIgnoringModifiers == "n" { showAdd(); return true }
            return false
        }
        if (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        if event.keyCode == 53 { escape(); return true }
        if !page.isSearch, (event.window?.firstResponder as? NSTextView)?.isEditable == true { return false }
        if case .item(let id) = page, !details, [36,76].contains(event.keyCode) {
            if let watch = pageWatch, watch.expected == nil && !currentExits(watch).isEmpty { useCurrent(id) }
            else { navigate(.baseline(id)) }
            return true
        }
        if !page.isSearch && !details && (event.keyCode == 123 || event.keyCode == 124) {
            stepTime(event.keyCode == 123 ? -1 : 1)
            return true
        }
        guard page.isSearch else { return false }
        switch event.keyCode {
        case 125: move(1)
        case 126: move(-1)
        case 36,76: submit()
        default: return false
        }
        return true
    }
}
