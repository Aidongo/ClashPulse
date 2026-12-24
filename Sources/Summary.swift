import Foundation

struct Pair: Equatable {
    var down = 0.0, up = 0.0
    var total: Double { down + up }
    static func + (a: Pair, b: Pair) -> Pair { Pair(down:a.down+b.down, up:a.up+b.up) }
}

let kilobyte = 1024.0, megabyte = 1024.0 * 1024
let widgetKind = "ClashPulseSummary"
let direct = "DIRECT"

func units(_ value: Double) -> (String,String) {
    var v = max(value,0), i = 0
    let suffix = ["B","KB","MB","GB","TB"]
    while v >= 1024 && i < suffix.count-1 { i += 1; v /= 1024 }
    let digits = i >= 2 && v < 10 ? 1 : 0
    return (String(format:"%.*f",digits,v),suffix[i])
}
func volume(_ value: Double, speed: Bool = false) -> String {
    if value == 0 { return "0" }
    let (n,u) = units(value)
    return n+" "+u+(speed ? "/s" : "")
}

enum Region {
    static func name(_ code: String) -> String {
        guard !code.isEmpty else { return "" }
        return Locale(identifier:"zh_Hans").localizedString(forRegionCode:code) ?? code
    }
    static func flag(_ code: String) -> String {
        guard valid.contains(code) else { return "" }
        return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar($0.value+127397) }))
    }
    static let valid = Set(Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0 != "ZZ" && $0.allSatisfy(\.isLetter) })
    static let terms = [
        "JP":["东京","日本","大阪","東京","tokyo","osaka","japan"],"SG":["新加坡","狮城","singapore"],
        "HK":["香港","hong kong"],"TW":["台湾","台灣","台北","taiwan","taipei"],
        "US":["美国","美國","洛杉矶","纽约","西雅图","united states","usa","los angeles","seattle"],
        "GB":["英国","伦敦","london","uk"],"KR":["韩国","首尔","seoul","korea"],
        "DE":["德国","法兰克福","germany","frankfurt"],"FR":["法国","巴黎","france","paris"],
        "CA":["加拿大","canada"],"AU":["澳大利亚","澳洲","悉尼","sydney","australia"],
        "CN":["中国","上海","北京","china"],"IN":["印度","india"],"NL":["荷兰","netherlands"]
    ]
    static func code(_ node: String) -> String {
        if node == direct || node == "REJECT" { return node }
        for c in node {
            let u = c.unicodeScalars
            if u.count == 2 && u.allSatisfy({ (127462...127487).contains($0.value) }) {
                let code = String(String.UnicodeScalarView(u.compactMap { Unicode.Scalar($0.value-127397) }))
                if valid.contains(code) { return code }
            }
        }
        let words = node.lowercased().split { !$0.isLetter }.map(String.init)
        let matches = terms.filter { code, names in
            words.contains(code.lowercased()) || names.contains {
                $0.first?.isASCII == false ? node.contains($0) : (" "+words.joined(separator:" ")+" ").contains(" "+$0+" ")
            }
        }
        return matches.count == 1 ? matches.first!.key : ""
    }
    static func label(_ node: String) -> String {
        if node == direct { return "直连" }
        let text = node.replacingOccurrences(of:flag(code(node)),with:"").trimmingCharacters(in:.whitespaces)
        return text.isEmpty ? node : text
    }
}

// Presentation only. Keys used for routing and persistence stay untouched.
enum ExitName {
    static let protocols: Set<String> = ["socks","socks4","socks5","http","https","ss","ssr","shadowsocks","vmess","vless","trojan","hysteria","hysteria2","hy2","tuic","wireguard","wg","snell","anytls","ssh"]
    private static let addresses = try! NSRegularExpression(pattern:#"\[[\da-fA-F:.]+\](?::\d+)?|(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?|[\da-fA-F]*:[\da-fA-F:]*:[\da-fA-F:]*|:\d{1,5}\b"#)
    static func label(_ raw: String, region: String = "") -> String {
        if raw == direct { return "直连" }
        let stripped = addresses.stringByReplacingMatches(in:raw,range:NSRange(raw.startIndex...,in:raw),withTemplate:" ")
        let plain = stripped.drop { !$0.isLetter && !$0.isNumber }
        let end = plain.lastIndex { $0.isLetter || $0.isNumber }
        let name = end.map { plain[...$0].split(whereSeparator: \.isWhitespace).joined(separator:" ") } ?? ""
        if !name.isEmpty && !protocols.contains(name.lowercased()) { return name }
        let country = region.nonempty ?? Region.code(raw)
        return country.isEmpty ? name.nonempty ?? "不确定" : Region.name(country)
    }
    static func labels(_ exits: [ActualExit]) -> [String:String] {
        let unique = Dictionary(exits.map { ($0.node,$0) },uniquingKeysWith:{ a,b in a.location == nil ? b : a })
        let names = unique.mapValues { label($0.node,region:$0.region) }
        let counts = Dictionary(grouping:names.values,by:{ $0 })
        return unique.mapValues { exit in
            let name = names[exit.node]!
            guard counts[name]!.count > 1, let last = exit.location?.ip.split(whereSeparator:{ $0 == "." || $0 == ":" }).last else { return name }
            return name+" ·"+last
        }
    }
}

func clockLabel(_ date:Date) -> String {
    let parts = Calendar.current.dateComponents([.hour,.minute],from:date)
    return String(format:"%02d:%02d",parts.hour ?? 0,parts.minute ?? 0)
}
