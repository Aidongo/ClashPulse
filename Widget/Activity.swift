import Foundation

extension Activity {
    static func snapshot(_ sample: Sample, summary: Summary) -> Activity {
        var counts = [String:Int]()
        var tcp = 0, udp = 0, direct = 0
        for row in sample.rows {
            let name = (row.process as NSString).lastPathComponent
            counts[String(name.prefix(60)), default:0] += 1
            if row.direct { direct += 1 }
            switch row.metadata.network?.lowercased() {
            case "tcp": tcp += 1
            case "udp": udp += 1
            default: break
            }
        }
        var groups: [Activity.Group] = []
        for (key,value) in counts { groups.append(Activity.Group(name:key,count:value)) }
        groups.sort {
            if $0.count == $1.count { return $0.name < $1.name }
            return $0.count > $1.count
        }
        return Activity(summary:summary,direct:direct,apps:Array(groups.prefix(3)),tcp:tcp,udp:udp)
    }
}
