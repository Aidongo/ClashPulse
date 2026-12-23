import Foundation

/// Rebuilt from the current connections before every dispatch. A queued
/// domain loses its authorization when the watch or expanded row disappears.
struct SourcesForProbe {
    var watched = [String:[String]]()
    var applications = [String:[String]]()
    var expanded: (String,String)?
    var targets = Set<String>()
    var dormant = [String]()
    var directHosts = Set<String>()
    var activeWatches = [Subject:Set<String>]()

    init(rows: [Line], watches: [Watch], focus: Focus?, detail: Line?) {
        let subjects = watches.flatMap { $0.isGroup ? $0.members ?? [] : [$0.id] }
        let domains = subjects.compactMap(\.host)
        let apps = Set(subjects.compactMap { if case .app(let name) = $0 { return name }; return nil })
        var active = Set<String>()
        for row in rows {
            let c = row.connection, node = c.node, host = c.host
            active.insert(host)
            if node == direct { directHosts.insert(host); continue }
            guard !node.hasPrefix("REJECT"), c.chains?.first != nil else { continue }
            if focus?.matches(c) == true { targets.insert(node) }
            let matchingGroups = watches.filter { $0.isGroup && $0.matches(c) }
            for watch in matchingGroups { activeWatches[watch.id,default:[]].insert(node); targets.insert(node) }
            if domains.contains(host) || matchingGroups.contains(where: { ($0.members ?? []).contains { $0.host.map { host == $0 || host.hasSuffix("."+$0) } ?? false } }) {
                activeWatches[.host(host),default:[]].insert(node)
                targets.insert(node)
                if watched[node]?.contains(host) != true { watched[node,default:[]].append(host) }
            }
            if apps.contains(c.process) {
                activeWatches[.app(c.process),default:[]].insert(node)
                targets.insert(node)
                if domain(host) != nil && applications[node]?.contains(host) != true {
                    applications[node,default:[]].append(host)
                }
            }
        }
        dormant = domains.filter { !active.contains($0) }
        if let c = detail?.connection, c.node != direct, let host = domain(c.host) {
            targets.insert(c.node)
            expanded = (c.node,host)
        }
    }
    func choices(_ node: String) -> [String] {
        var list = watched[node] ?? []
        if let expanded, expanded.0 == node { list.append(expanded.1) }
        list += applications[node] ?? []
        return list.filter { !directHosts.contains($0) }
    }
}

struct Detection {
    // Fixed public Cloudflare service, independent of any local configuration.
    static let publicTraceHost = ["www", "cloudflare", "com"].joined(separator:".")
    let initial: String?
    var interval = 300.0
    var refreshed: Double?
    var tried = Set<String>()
    var triedForNode = [String:Set<String>]()
    var lastTargets = [String:Set<String>]()
    var attempts = [String:Int]()
    var pending = [String:String]()
    var queue = ProbeQueue()
    var evidence = Evidence()

    // Previous results are display-only until the entire fallback chain for
    // their node finishes. A failed request is not a failed five-minute round.
    private var refreshing = Set<String>()
    private var missed = Set<String>()
    private var previousWatches = [Subject:Set<String>]()
    private var quietWatches = [Subject:Set<String>]()
    private var dormant = Set<String>()
    private(set) var quietDormant = Set<String>()

    init(initial: String?) { self.initial = initial }

    private mutating func discard(_ node: String) {
        evidence.discard(node)
        refreshing.remove(node)
        missed.remove(node)
    }

    private mutating func refresh(at time: Double, sources: SourcesForProbe) {
        guard refreshed == nil || time-(refreshed ?? time) >= interval else { return }
        if refreshed != nil {
            quietWatches = previousWatches
            quietDormant = dormant
            refreshing = evidence.beginRound(keeping:sources.targets)
            missed.formIntersection(refreshing)
        }
        refreshed = time
        tried = queue.active
        triedForNode.removeAll()
        lastTargets.removeAll()
        attempts.removeAll()
    }
    mutating func reset(nodes: Set<String>, host: String?) {
        for node in nodes where node != direct {
            for key in triedForNode[node] ?? [] { tried.remove(key) }
            triedForNode[node] = nil
            attempts[node] = nil
            for key in evidence.hosts.keys where evidence.hosts[key]?.route?.node == node { tried.remove(key) }
            discard(node)
        }
        if let host { quietDormant.remove(host); tried.remove(host); evidence.hosts[host] = nil }
        if !nodes.isEmpty, nodes != [direct], let initial { tried.remove(initial) }
    }
    func checking(_ node: String, _ host: String? = nil, watch: Subject? = nil) -> Bool {
        if node == direct { return false }
        if refreshing.contains(node) {
            if let watch { return quietWatches[watch]?.contains(node) != true }
            return false
        }
        if let host, queue.busy(host) { return true }
        if pending.values.contains(node) { return true }
        return initial.map { queue.busy($0) && evidence.samples(node).isEmpty } ?? false
    }
    mutating func take(_ sources: SourcesForProbe, at time: Double, allowInitial: Bool = true) -> [String] {
        refresh(at:time,sources:sources)
        for (watch,nodes) in quietWatches {
            quietWatches[watch] = nodes.intersection(sources.activeWatches[watch] ?? [])
        }
        previousWatches = sources.activeWatches
        dormant = Set(sources.dormant)
        quietDormant.formIntersection(dormant)
        pending = pending.filter { queue.active.contains($0.key) }
        var targets = [String:Set<String>]()
        for node in sources.targets {
            for host in sources.choices(node) { targets[host,default:[]].insert(node) }
        }
        // A live route change can make a previously exhausted domain useful
        // again. The queue retains the start time and enforces the cooldown.
        for (host,nodes) in targets where host != initial && !queue.active.contains(host) {
            if let old = lastTargets[host], !nodes.isSubset(of:old) { tried.remove(host) }
            lastTargets[host] = nodes
        }
        if allowInitial, let initial, !sources.directHosts.contains(initial),
           !tried.contains(initial) || queue.active.contains(initial) {
            queue.enqueue(initial)
            let jobs = queue.take(at:time,allowed:[initial])
            tried.formUnion(jobs)
            return jobs
        }
        var candidates = [String]()
        for node in sources.targets.sorted() {
            guard refreshing.contains(node) || evidence.samples(node).isEmpty,
                  !pending.values.contains(node) else { continue }
            for host in sources.choices(node) {
                let fromApp = !(sources.watched[node]?.contains(host) ?? false) && sources.expanded?.1 != host
                if fromApp && (attempts[node] ?? 0) >= 3 { continue }
                guard !tried.contains(host), pending[host] == nil else { continue }
                pending[host] = node
                candidates.append(host)
                break
            }
        }
        for node in refreshing where !pending.values.contains(node) {
            if !sources.targets.contains(node) || missed.contains(node) {
                discard(node)
            } else {
                missed.insert(node)
                refreshing.remove(node)
            }
        }
        for host in sources.dormant where !tried.contains(host) {
            candidates.append(host)
        }
        for host in candidates { queue.enqueue(host) }
        let jobs = queue.take(at:time,allowed:Set(candidates))
        for host in jobs {
            tried.insert(host)
            if let node = pending[host] {
                triedForNode[node,default:[]].insert(host)
                if !(sources.watched[node]?.contains(host) ?? false) && sources.expanded?.1 != host {
                    attempts[node,default:0] += 1
                }
            }
        }
        return jobs
    }
    mutating func finish(_ host: String, result: Finding) {
        queue.finish(host)
        quietDormant.remove(host)
        pending[host] = nil
        if let node = result.route?.node, result.location != nil, node != direct {
            // Remove old samples before publishing a new address, avoiding
            // a spurious conflict between consecutive rounds.
            if refreshing.contains(node) || missed.contains(node) { discard(node) }
        }
        evidence.record(result,for:host)
    }
}
