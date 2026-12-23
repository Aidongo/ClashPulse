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
