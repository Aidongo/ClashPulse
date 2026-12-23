import Foundation

@main struct Check {
    static func main() throws {
        let fixture = #"{"downloadTotal":2000,"uploadTotal":100,"connections":[{"id":"1","metadata":{"host":"","sniffHost":"demo.invalid","processPath":"/Apps/Example","destinationPort":443},"chains":["示例节点","示例策略"],"download":20,"upload":30}]}"#
        let s = try JSONDecoder().decode(Sample.self, from: Data(fixture.utf8))
        let row = s.rows[0]
        precondition(row.target == "demo.invalid:443" && row.node == "示例节点" && row.path == "示例策略 → 示例节点" && row.matches("example"))
        var meter = Meter()
        precondition(meter.update(s, at: 0).rate == nil)
        let next = Sample(downloadTotal: 3000, uploadTotal: 102, connections: nil)
        let measured = meter.update(next, at: 2)
        precondition(measured.rate == Pair(down: 500, up: 1) && measured.count == 0)
        precondition(meter.update(s, at: 3).rate == nil)
        precondition(meter.update(s, at: 23).rate == nil)
        precondition(meter.update(nil).count == nil && meter.update(s, at: 24).rate == nil)
        for i in 25...70 { _ = meter.update(s, at: Double(i)) }
        let snapshot = meter.update(s, at: 71)
        precondition(snapshot.history.count == 30)
        let keys = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as! [String:Any]
        precondition(Set(keys.keys) == ["date","count","rate","history"])
        print("通过：连接解析、链路、搜索、速率、计数器重置、离线恢复、历史上限、快照字段。")
        if CommandLine.arguments.contains("--live") {
            var live = Meter()
            let a = try Sample.fetch()
            _ = live.update(a)
            Thread.sleep(forTimeInterval: 2)
            let b = try Sample.fetch()
            let result = live.update(b)
            precondition(result.rate != nil && result.count == b.rows.count)
            print("本机两次采样通过，活跃数 \(b.rows.count)，有节点链路的连接 \(b.rows.filter { !($0.chains ?? []).isEmpty }.count)。")
        }
    }
}
