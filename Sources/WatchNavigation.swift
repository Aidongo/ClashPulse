import SwiftUI

enum WatchPage: Hashable {
    case apps, add, item(Subject), baseline(Subject), nodes(Subject), members(Subject), join(Subject,viaMembers:Bool)
    var target: Subject? {
        switch self { case .apps,.add: return nil
        case .item(let id),.baseline(let id),.nodes(let id),.members(let id),.join(let id,_): return id }
    }
    var parent: Self {
        switch self {
        case .apps,.add,.item: return .apps
        case .baseline(let id),.members(let id): return .item(id)
        case .nodes(let id): return .baseline(id)
        case .join(let id,let via): return via ? .members(id) : .item(id)
        }
    }
    var depth: Int {
        switch self { case .apps: return 0; case .add: return 1; case .item: return 2; case .baseline,.members: return 3; case .nodes,.join: return 4 }
    }
    var isSearch: Bool { switch self { case .add,.join: return true; default: return false } }
}

extension ActualExit {
    // Both the dim preview and the action must prefer direct over any
    // incidental measurement attached to a sampled connection.
    var suggestedBaseline: Expectation {
        if node == direct { return .node(direct) }
        return location.map { .ip($0.ip) } ?? .node(node)
    }
}

struct RemovedWatch {
    let watch: Watch
    var index: Int
    let route: RouteMonitor.Archive
    let selected: Bool
    let active: Bool
    let nonce = UUID()
}

extension Monitor {
    static let gptID = Subject.group("preset-gpt")
    static let gptMembers: [Subject] = [.app("ChatGPT")]+["openai.com","chatgpt.com","oaistatic.com","oaiusercontent.com"].map(Subject.host)
    var pageWatch: Watch? { page.target.flatMap { id in watches.first { $0.id == id } } }
    func navigate(_ next: WatchPage) {
        guard next != page || (next == .apps && focus != nil) else { return }
        commitName()
        returnTask?.cancel()
        let switched = next.target != nil && page.target != nil && next.target != page.target
        pageDirection = switched ? 0 : (next.depth - page.depth).signum()
        let target = next.target.map(Focus.item)
        if target != focus { focus = target }
        page = next
        inputError = ""
        if next.isSearch { search = ""; cursor = 0; freezeCandidates() }
        else { candidateOrder = []; search = "" }
        if case .item = next { system.refreshPermission(); system.refreshLogin() }
    }
    func showAdd() { resetInspection(); navigate(page == .add ? .apps : .add) }
    func freezeCandidates(keepingOrder: Bool = false) {
        guard page.isSearch else { return }
        let q = search.trimmingCharacters(in:.whitespacesAndNewlines)
        var result = [Subject](), seen = Set<Subject>()
        let existing = pageWatch.map { Set($0.members ?? [$0.id]) } ?? Set(watches.map(\.id))
        if page == .add, (q.isEmpty || "gpt chatgpt openai".localizedCaseInsensitiveContains(q)),
           !watches.contains(where: { $0.isGroup && Set(Self.gptMembers).isSubset(of:Set($0.members ?? [])) }) {
            result.append(Self.gptID); seen.insert(Self.gptID)
        }
        if let host = domain(q) { result.append(.host(host)); seen.insert(.host(host)) }
        for row in traffic.rows {
            for id in [Subject.app(row.connection.process),.host(row.connection.host)] {
                guard !id.name.isEmpty, !existing.contains(id),
                      q.isEmpty || id.name.localizedCaseInsensitiveContains(q) || traffic.title(id).localizedCaseInsensitiveContains(q),
                      id.host == nil || domain(id.name) != nil, seen.insert(id).inserted else { continue }
                result.append(id)
            }
        }
        let values = result.filter { !existing.contains($0) }
        let known = Set(candidateOrder)
        let ordered = keepingOrder ? candidateOrder+values.filter { !known.contains($0) } : values
        if ordered != candidateOrder { candidateOrder = ordered }
    }
    func chooseCandidate(_ id: Subject) {
        if case .join(let target,_) = page { addMember(id,to:target); return }
        guard page == .add else { return }
        if id == Self.gptID {
            guard !watches.contains(where:{$0.isGroup && Set(Self.gptMembers).isSubset(of:Set($0.members ?? []))}) else { return }
            let watch = Watch(id:.group(UUID().uuidString),groupName:"GPT",members:Self.gptMembers)
            insert(watch)
        } else { add(id) }
    }
    func add(_ id: Subject) {
        guard !contains(id), id.host == nil || domain(id.name) == id.name else { return }
        if removal?.watch.id == id { undoRemoval(); navigate(.item(id)); return }
        var watch = Watch(id:id)
        // A group may still own the original URL after conversion. Keep the
        // new single's widgets, records and mute actions on a distinct key.
        if (watches + [removal?.watch].compactMap { $0 }).contains(where:{ $0.accepts(watch.linkToken) }) {
            watch.instanceToken = UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
        }
        insert(watch)
    }
    private func insert(_ watch: Watch) {
        if removal != nil { removal?.index += 1 }
        watches.insert(watch,at:0)
        if watch.isGroup { refreshGroups() }
        navigate(.item(watch.id))
        drain(); remember(); save()
        if watch.isGroup { reschedule() }
    }
    @discardableResult func update(_ value: Watch) -> Bool {
        var value = value
        if value.isGroup {
            let name = value.title.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !name.isEmpty, !(value.members ?? []).isEmpty else { return false }
            value.groupName = name
        }
        if case .ip(let ip) = value.expected {
            guard let normalized = normalizedIP(ip) else { inputError = "不是有效的 IP"; return false }
            value.expected = .ip(normalized)
        }
        if case .node(let node) = value.expected, node.isEmpty { return false }
        let index = watches.firstIndex { $0.id == value.id }
        if value.expected != index.flatMap({watches[$0].expected}) {
            value.reference = traffic.rows.filter { value.matches($0.connection) }.compactMap { evidence.resolve($0.connection.host,node:$0.connection.node).location }
            value.route = nil
            routing.reset(value,at:Date()); system.withdraw(value.tokens)
        }
        if value.reminders == false { routing.cancelPending(value) }
        if let index { watches[index] = value } else { watches.append(value) }
        if value.expected != nil { system.firstExpectation() }
        inputError = ""; refreshGroups(); save(); reschedule(); onChange?()
        return true
    }
    func setBaseline(_ expected: Expectation?,for id: Subject,returnAfter: Bool = true) {
        guard var watch = watches.first(where:{$0.id == id}) else { return }
        returnTask?.cancel()
        watch.expected = expected
        guard update(watch), returnAfter else { return }
        let from = page
        returnTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for:.milliseconds(220))
            guard !Task.isCancelled, let self, self.page == from, self.contains(id) else { return }
            self.navigate(.item(id))
        }
    }
    private func modelRows(_ watch: Watch) -> [Line] {
        traffic.rows.filter { watch.matches($0.connection) }
    }
    func currentExits(_ watch: Watch) -> [ActualExit] {
        let result = routing.results[watch.id]
        let rows = modelRows(watch)
        let values: [ActualExit]
        if let actual = result?.actual, !actual.isEmpty { values = actual }
        else if !rows.isEmpty {
            values = Array(Set(rows.map { row in
                let c = row.connection
                return ActualExit(node:c.node,location:evidence.resolve(c.host,node:c.node).location)
            }))
        }
        else {
            values = exits(watch.id).compactMap { node,exit in
                let key = node.isEmpty ? watch.nodes?.first(where:{ watch.recorded($0) == exit.location }) ?? (exit == .local ? direct : "") : node
                guard !key.isEmpty, !key.hasPrefix("REJECT") else { return nil }
                return ActualExit(node:key,location:exit.location)
            }
        }
        return values.filter { !$0.node.hasPrefix("REJECT") && !$0.node.isEmpty && $0.node != "未报告" }.sorted { a,b in
            let aw = result?.wrong.contains(a) == true, bw = result?.wrong.contains(b) == true
            return aw != bw ? aw : a.key < b.key
        }
    }
    func useCurrent(_ id: Subject) {
        guard let watch = watches.first(where:{$0.id == id}) else { return }
        let actual = currentExits(watch)
        guard actual.count == 1, let exit = actual.first else { if actual.count > 1 { navigate(.baseline(id)) }; return }
        setBaseline(exit.suggestedBaseline,for:id,returnAfter:false)
    }
    func recommendedNode(_ watch: Watch,exits: [ActualExit]) -> (node:String,share:Double)? {
        guard let usual = routing.records.usage[watch.linkToken]?.recommendation,
              !exits.contains(where:{$0.node == usual.node}) else { return nil }
        return (usual.node,usual.share)
    }
    func setReminders(_ enabled: Bool,for id: Subject) {
        guard var watch = watches.first(where:{$0.id == id}) else { return }
        watch.reminders = enabled
        update(watch)
    }
    func commitName() {
        guard let edit = editingName else { return }
        editingName = nil
        rename(edit.id,to:edit.text)
    }
    func rename(_ id: Subject,to name: String) {
        guard var watch = watches.first(where:{$0.id == id}), watch.isGroup else { return }
        let trimmed = name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != watch.title else { return }
        watch.groupName = trimmed; _ = update(watch)
    }
    func addMember(_ member: Subject,to id: Subject) {
        guard let index = watches.firstIndex(where:{$0.id == id}), member.host == nil || domain(member.name) == member.name else { return }
        let old = watches[index]
        if case .group = member { return }
        guard !(old.members ?? [id]).contains(member), !member.name.isEmpty else { return }
        if old.isGroup {
            var watch = old; watch.members = (watch.members ?? [])+[member]
            watches[index] = watch; refreshGroups(); save(); navigate(.members(id)); drain(); onChange?()
        } else {
            var group = Watch(id:.group(UUID().uuidString),last:old.last,change:old.change,nodes:old.nodes,
                groupName:traffic.title(id),members:[id,member],expected:old.expected,reference:old.reference,
                reminders:old.reminders,mutedUntil:old.mutedUntil,route:old.route,previousTokens:(old.previousTokens ?? [])+[old.linkToken])
            // Preserve the exact original name even when the display resolver changes later.
            if group.title.isEmpty { group.groupName = old.title }
            routing.migrate(old,to:group); watches[index] = group
            if activeWatches.remove(id) != nil { activeWatches.insert(group.id) }
            var history = traffic.history
            for i in history.points.indices {
                let point = history.points[i]
                history.points[i].values[.item(group.id)] = point.values[.item(id)]
                history.points[i].shares[group.id] = point.shares[id]
                if history.points[i].wrong.remove(id) != nil { history.points[i].wrong.insert(group.id) }
            }
            traffic.history = history
            refreshGroups(); save(); navigate(.members(group.id)); reschedule(); onChange?()
        }
    }
    func removeMember(_ member: Subject,from id: Subject) {
        guard let i = watches.firstIndex(where:{$0.id == id}), (watches[i].members ?? []).count > 1 else { return }
        watches[i].members?.removeAll { $0 == member }; refreshGroups(); save(); onChange?()
    }
    func refreshGroups() {
        traffic.groupNames = Dictionary(watches.filter(\.isGroup).map { ($0.id.name,$0.title) },uniquingKeysWith:{ _,b in b })
        let groups = watches.filter(\.isGroup)
        traffic.rows = traffic.rows.map { row in
            var connection = row.connection
            connection.groupIDs = Set(groups.filter { $0.matches(connection) }.map { $0.id.name })
            return Line(connection:connection,speed:row.speed,age:row.age)
        }
    }
    func remove(_ id: Subject) {
        guard let i = watches.firstIndex(where:{$0.id == id}) else { return }
        commitName()
        let watch = watches[i]
        removalTask?.cancel()
        removal = RemovedWatch(watch:watch,index:i,route:routing.archive(watch),selected:focus == .item(id),active:activeWatches.remove(id) != nil)
        system.withdraw(watch.tokens); routing.remove(watch)
        watches.remove(at:i); navigate(.apps); refreshGroups(); save(); reschedule(); onChange?()
        let nonce = removal!.nonce
        let expiry = DispatchWorkItem { [weak self] in
            guard self?.removal?.nonce == nonce else { return }
            self?.removal = nil
        }
        removalTask = expiry
        DispatchQueue.main.asyncAfter(deadline:.now()+5,execute:expiry)
    }
    func undoRemoval() {
        guard let saved = removal, !contains(saved.watch.id) else { return }
        removalTask?.cancel(); removal = nil
        watches.insert(saved.watch,at:min(saved.index,watches.count))
        routing.restore(saved.route,to:saved.watch)
        if saved.active { activeWatches.insert(saved.watch.id) }
        refreshGroups(); save(); reschedule()
        scheduleNotice(time:uptime())
        if saved.selected { navigate(.item(saved.watch.id)) }
        onChange?()
    }
    func mute(_ token: String, at date: Date = Date(), calendar: Calendar = .current) {
        guard let i = watches.firstIndex(where:{$0.accepts(token)}) else { return }
        watches[i].mutedUntil = calendar.dateInterval(of:.day,for:date)!.end
        routing.cancelPending(watches[i]); save(); system.withdraw(watches[i].tokens); onChange?()
    }
    func toggleMute(_ id: Subject) {
        guard let i = watches.firstIndex(where:{$0.id == id}) else { return }
        if (watches[i].mutedUntil ?? .distantPast) > Date() { watches[i].mutedUntil = nil; save(); onChange?() }
        else { mute(watches[i].linkToken) }
    }
    func clear(all: Bool, at date: Date = Date()) {
        removalTask?.cancel(); removal = nil
        system.withdraw(watches.flatMap(\.tokens))
        routing = RouteMonitor()
        ledger = Ledger(); ledger.ledgerID = UUID().uuidString; ledger.clearedAt = date; ledger.running = true
        day = ledger.update(nil,at:date)
        if all { editingName = nil; watches.removeAll(); navigate(.apps) }
        else { for i in watches.indices { watches[i].route = nil } }
        save(); reschedule(); onChange?()
    }
}

extension Watch {
    func manualAddress(_ exits: [ActualExit]) -> String? {
        guard case .ip(let address) = expected, !exits.contains(where:{ $0.location?.ip == address }) else { return nil }
        return address
    }
}
