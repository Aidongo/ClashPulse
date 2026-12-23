import Foundation
import Darwin

struct Pair: Codable, Equatable {
    let down, up: Double
}

struct Summary: Codable {
    let date: Date
    let count: Int?
    let rate: Pair?
    let history: [Pair]
    static var blank: Self { Self(date: Date(), count: nil, rate: nil, history: []) }
    static let kind = "ClashPulseSummary"
}

func volume(_ value: Double, speed: Bool = false) -> String {
    var v = max(value, 0)
    let units = ["B","KB","MB","GB","TB"]
    var i = 0
    while v >= 1024 && i < units.count-1 { v /= 1024; i += 1 }
    return String(format: v < 100 && i > 0 ? "%.1f" : "%.0f", v) + " " + units[i] + (speed ? "/s" : "")
}
