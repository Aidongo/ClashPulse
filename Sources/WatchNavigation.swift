import SwiftUI

enum WatchPage: Hashable {
    case apps, add, item(Subject), baseline(Subject), members(Subject)
    var target: Subject? {
        switch self { case .apps,.add: return nil
        case .item(let id),.baseline(let id),.members(let id): return id }
    }
    var parent: Self {
        switch self {
        case .apps,.add,.item: return .apps
        case .baseline(let id),.members(let id): return .item(id)
        }
    }
    var depth: Int {
        switch self { case .apps: return 0; case .add: return 1; case .item: return 2; case .baseline,.members: return 3 }
    }
    var isSearch: Bool { switch self { case .add,.baseline,.members: return true; default: return false } }
}

extension ActualExit {
    // Prefer direct over any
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
        if page.isSearch {
            savedSearch[page] = SearchPosition(query:search,cursor:cursor,offset:searchList?.contentView.bounds.minY ?? 0)
            searchList = nil
        }
        let switched = next.target != nil && page.target != nil && next.target != page.target
        pageDirection = switched ? 0 : (next.depth - page.depth).signum()
        let target = next.target.map(Focus.item)
        if target != focus { focus = target }
        page = next
        inputError = ""
        if next.isSearch {
            let saved = savedSearch[next]
            search = saved?.query ?? ""
            freezeCandidates()
            let count = baselineOptions?.count ?? candidateOrder.count
            cursor = max(0,min(saved?.cursor ?? 0,count-1))
        }
        else { candidateOrder = []; search = "" }
        if case .item = next { system.refreshPermission(); system.refreshLogin() }
    }
    func showAdd() { resetInspection(); navigate(page == .add ? .apps : .add) }
    func freezeCandidates(keepingOrder: Bool = false) {
        guard page.isSearch else { return }
        if case .baseline = page { return }
        if case .members = page, search.isEmpty { candidateOrder = []; return }
        let q = search.trimmingCharacters(in:.whitespacesAndNewlines)
        var result = [Subject](), seen = Set<Subject>()
        let existing = pageWatch.map { Set($0.members ?? [$0.id]) } ?? Set(watches.map(\.id))
        if page == .add, (q.isEmpty || "gpt chatgpt openai".localizedCaseInsensitiveContains(q)),
           !watches.contains(where: { $0.isGroup && Set(Self.gptMembers).isSubset(of:Set($0.members ?? [])) }) {
            result.append(Self.gptID); seen.insert(Self.gptID); seen.insert(.app("ChatGPT"))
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
        if case .members(let target) = page {
            search = ""; cursor = 0
            addMember(id,to:target)
            savedSearch[.members(target)] = nil
            return
        }
        guard page == .add else { return }
        defer { if page != .add { savedSearch[.add] = nil } }
        if id == Self.gptID {
            guard !watches.contains(where:{$0.isGroup && Set(Self.gptMembers).isSubset(of:Set($0.members ?? []))}) else { return }
            let watch = Watch(id:.group(UUID().uuidString),groupName:"ChatGPT",members:Self.gptMembers)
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
            guard let normalized = normalizedIP(ip) else { inputError = "invalid"; return false }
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
            self.savedSearch[from] = nil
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
                if history.points[i].wrong.remove(id) != nil {
                    history.points[i].wrong.insert(group.id)
                    history.points[i].incidentStarts[id] = nil
                    history.points[i].incidentStarts[group.id] = point.incidentStarts[id]
                }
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
        savedSearch = savedSearch.filter { $0.key.target != id }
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
        if all { editingName = nil; watches.removeAll(); navigate(.apps); savedSearch = [:] }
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

struct BaselineOption: Identifiable {
    let value: Expectation?
    let name,region,kind,hint:String
    var id:String { (kind == "IP" ? "i:" : "n:")+(value?.label ?? "") }
}
extension Monitor {
    var searchPrompt:String { if case .baseline = page { return "节点或 IP" }; return "应用或域名" }
    var baselineOptions:[BaselineOption]? {
        guard case .baseline = page, let watch = pageWatch else { return nil }
        let exits = currentExits(watch)
        let q = search.trimmingCharacters(in:.whitespacesAndNewlines)
        var options = [BaselineOption]()
        let typed = normalizedIP(q)
        if !q.isEmpty && (typed != nil || q.allSatisfy({ $0.isNumber || $0 == "." || $0 == ":" }) || q.contains(":")) {
            guard let ip = typed else { return [] }
            let region = exits.first(where:{$0.location?.ip == ip})?.region ?? ""
            return [BaselineOption(value:.ip(ip),name:ip,region:region,kind:"IP",hint:"IP 变了就提醒")]
        }
        var seen = Set<String>()
        if q.isEmpty {
            for exit in exits where exit.node != direct {
                guard let ip = exit.location?.ip,seen.insert(ip).inserted else { continue }
                options.append(.init(value:.ip(ip),name:ip,region:exit.region,kind:"IP",hint:"IP 变了就提醒"))
            }
        }
        if q.isEmpty,let ip = watch.manualAddress(exits) {
            options.append(.init(value:.ip(ip),name:ip,region:watch.baselineRegion,kind:"IP",hint:"IP 变了就提醒"))
        }
        let usual = recommendedNode(watch,exits:exits)
        seen = [direct]
        let list = exits.map(\.node) + [usual?.node].compactMap { $0 } + (catalog ?? traffic.activeNodes).sorted()
        let nodes = list.filter { !$0.hasPrefix("REJECT") && $0 != "未报告" && seen.insert($0).inserted }
        let all = nodes.map { key in
            exits.first(where:{$0.node == key}) ?? ActualExit(node:key,location:evidence.resolve(nil,node:key).location ?? watch.recorded(key))
        }
        let names = ExitName.labels(all)
        for exit in all {
            let name = names[exit.node] ?? exit.node, region = exit.region.nonempty ?? evidence.region(exit.node)
            guard q.isEmpty || [name,exit.node,Region.name(region),region].contains(where:{$0.localizedCaseInsensitiveContains(q)}) else { continue }
            let common = exit.node == usual?.node
            let hint = common ? "近 7 天占 \(Int(((usual?.share ?? 0)*100).rounded()))%，换了节点才提醒" : "换了节点才提醒"
            options.append(.init(value:.node(exit.node),name:name,region:region,kind:common ? "常用" : "节点",hint:hint))
        }
        if q.isEmpty || "直连 DIRECT".localizedCaseInsensitiveContains(q) {
            options.append(.init(value:.node(direct),name:"直连",region:direct,kind:"",hint:"换了节点才提醒"))
        }
        if watch.expected != nil && (q.isEmpty || "不设".contains(q)) {
            options.append(.init(value:nil,name:"不设",region:"",kind:"",hint:"不设基准"))
        }
        return options
    }
}
