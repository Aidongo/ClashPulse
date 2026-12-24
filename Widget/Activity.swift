import Foundation

struct Activity {
    struct RegionCount {
        let code: String
        let count: Int
    }
    struct Item: Identifiable {
        let name: String
        let application: Bool
        let icon: String?
        let codes: [String]
        let previous: String?
        let id: String
        var group = false
        var wrong = false
        var inactive = false
        var ip: String?
        var app: String?
        var missing = false
    }
    var day: DayUsage
    var offline: Bool
    var regions: [RegionCount] = []
    var items: [Item] = []
    var showIP = true
    var date: Date { day.last }

    static var unavailable: Activity {
        var ledger = Ledger()
        return Activity(day:ledger.update(nil,at:Date()),offline:true)
    }

    static func snapshot(_ sample: Sample?, day: DayUsage, watches: [Watch],records:RouteRecords? = nil) -> Self {
        let rows = sample?.rows.filter { !$0.isProbe } ?? []
        var countries = [String:Set<String>]()
        for watch in watches {
            for node in watch.nodes ?? [] {
                if let loc = watch.recorded(node) { countries[node,default:[]].insert(loc.region) }
            }
        }
        var counts = [String:Int]()
        for row in rows where !row.node.hasPrefix("REJECT") {
            let codes = countries[row.node]
            let region = codes == nil ? Region.code(row.node) : codes?.count == 1 ? codes!.first! : ""
            counts[region,default:0] += 1
        }
        let regions = counts.map { RegionCount(code:$0.key,count:$0.value) }.sorted {
            if $0.code == direct || $1.code == direct { return $1.code == direct && $0.code != direct }
            return $0.count == $1.count ? $0.code < $1.code : $0.count > $1.count
        }
        let items = watches.map { watch -> Item in
            let active = rows.filter(watch.matches).filter { !$0.node.hasPrefix("REJECT") }
            let nodes = Set(active.map(\.node))
            let saved = watch.route
            let savedNodes = Set(saved?.actual.map(\.node) ?? [])
            let valid = !savedNodes.isEmpty && savedNodes.isSubset(of:nodes)
            let recent = records?.recent[watch.linkToken]
            let liveIncident = recent.map { record in
                record.end == nil && record.expected == watch.expected &&
                    day.last.timeIntervalSince(record.lastActivity ?? record.start) <= 1800 &&
                    record.correctSince.map { day.last.timeIntervalSince($0) < 120 } != false
            } ?? (saved?.status == .wrong)
            let wrong = watch.expected != nil && saved?.status != .missing && liveIncident
            let codes: [String]
            if saved?.status == .missing || saved?.status == .unverified { codes = [] }
            else if nodes.isEmpty { codes = savedNodes.isEmpty ? watch.last.map(\.region) : saved?.actual.map(\.region) ?? [] }
            else if valid { codes = saved?.actual.map(\.region) ?? [] }
            else { codes = nodes.sorted().map { $0 == direct ? direct : watch.recorded($0)?.region ?? "" } }
            let matching = !nodes.isEmpty && nodes == Set(watch.nodes ?? [])
            let name = watch.isGroup ? watch.title : watch.id.host ?? active.first?.displayProcess ?? AppDisplay.name(watch.id.name,path:nil)
            let previous = watch.expected == nil && matching ? watch.change?.region : nil
            let value = wrong ? (saved?.wrong.first ?? saved?.actual.first ?? recent?.actual.first) : nil
            let location: Location?
            if wrong { location = value?.location }
            else if saved?.status == .unverified || saved?.status == .missing { location = nil }
            else if valid || nodes.isEmpty { location = savedNodes.isEmpty ? watch.last.first : saved?.actual.first?.location }
            else { location = nodes.sorted().first.flatMap(watch.recorded) }
            let app = watch.iconApp
            let icon = app.flatMap { name in rows.first(where:{$0.process == name})?.appPath }
            return Item(name:name,application:app != nil,icon:icon,
                        codes:value.map { [$0.region] } ?? codes,previous:wrong ? watch.baselineRegion : previous,
                        id:watch.linkToken,group:watch.isGroup,wrong:wrong,
                        inactive:!wrong && (nodes.isEmpty || (saved?.status == .idle && !savedNodes.isEmpty) || saved?.status == .unavailable),
                        ip:location?.ip.nonempty,app:app,missing:saved?.status == .missing)
        }.enumerated().sorted { a,b in
            a.element.wrong == b.element.wrong ? a.offset < b.offset : a.element.wrong
        }.prefix(6).map(\.element)
        return Self(day:day,offline:sample == nil,regions:regions,items:items)
    }

    static var demo: Activity {
        let calendar = Calendar.current
        let day = calendar.dateInterval(of:.day,for:Date())!
        let now = day.start.addingTimeInterval(14*3600+32*60)
        var segments = [IntervalUsage]()
        var weights = [Double]()
        for i in 0..<59 {
            let h = Double(i)/4
            func peak(_ center: Double, _ deviation: Double) -> Double {
                exp(-pow((h-center)/deviation,2)/2)
            }
            let noise = 0.5+0.5*sin(Double(i)*2.61)
            let floor = h < 8 ? 0.043+noise*0.015 : 0.14+noise*0.13
            weights.append(floor+0.45*peak(9.6,0.42)+0.91*peak(11.4,0.47)+0.32*peak(13.1,0.29)+0.42*peak(14.6,0.53))
        }
        let duration = now.timeIntervalSince(day.start)/Double(weights.count)
        let scale = (4.2*1024+610)*megabyte/weights.reduce(0,+)
        for i in weights.indices {
            let a = day.start.addingTimeInterval(duration*Double(i))
            segments.append(IntervalUsage(start:a,end:a.addingTimeInterval(duration),down:weights[i]*scale*(4.2*1024/(4.2*1024+610)),up:weights[i]*scale*(610/(4.2*1024+610))))
        }
        let usage = DayUsage(day:day,intervals:segments,first:day.start,last:now)
        return Activity(day:usage,offline:false,regions:[
            RegionCount(code:"JP",count:28),RegionCount(code:"US",count:11),RegionCount(code:direct,count:9)
        ],items:[
            Item(name:"GPT",application:false,icon:nil,codes:["US"],previous:"JP",id:"a",group:true,wrong:true),
            Item(name:AppDisplay.name("Terminal",path:nil),application:true,icon:"/System/Applications/Utilities/Terminal.app",codes:["JP"],previous:nil,id:"b"),
            Item(name:"git.example",application:false,icon:nil,codes:[direct],previous:nil,id:"c"),
            Item(name:AppDisplay.name("Music",path:nil),application:true,icon:"/System/Applications/Music.app",codes:[direct],previous:nil,id:"d")
        ])
    }
}

// Split at half-hour boundaries and at every gap. No implicit zero samples.
extension DayUsage {
    struct Slice {
        let start:Date
        var end:Date
        var bytes:Double
        var rate:Double { bytes/max(0.001,end.timeIntervalSince(start)) }
    }
    var rolling:[Slice] {
        let range = DateInterval(start:last.addingTimeInterval(-86400),end:last)
        var result = [Slice]()
        for item in history.isEmpty ? intervals : history {
            guard let piece = item.clipped(to:range) else { continue }
            var cursor = piece.start
            while cursor < piece.end {
                let bucket = floor(cursor.timeIntervalSince(day.start)/1800)
                let edge = day.start.addingTimeInterval((bucket+1)*1800)
                let end = min(edge,piece.end)
                guard end > cursor else { break }
                let bytes = piece.rate*end.timeIntervalSince(cursor)
                if let prior = result.last, prior.end == cursor,prior.start >= edge.addingTimeInterval(-1800) {
                    result[result.count-1].bytes += bytes
                    result[result.count-1].end = end
                } else { result.append(Slice(start:cursor,end:end,bytes:bytes)) }
                cursor = end
            }
        }
        return result
    }
}
