import Foundation
import Darwin

func secureFolder(_ url: URL) throws {
    try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
}

struct SavedRoute: Codable, Equatable {
    var status: RouteStatus
    var actual: [ActualExit]
    var wrong: [ActualExit]
}

struct LocalStore {
    let folder: URL
    static var host: Self {
        let home = getpwuid(getuid()).map { String(cString:$0.pointee.pw_dir) } ?? NSHomeDirectory()
        return Self(folder:URL(fileURLWithPath:home).appendingPathComponent("Library/Application Support/cn.arbin.ClashPulse"))
    }
    func read<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let data = try? Data(contentsOf:folder.appendingPathComponent(name)) else { return nil }
        return try? PropertyListDecoder().decode(type,from:data)
    }
    func write<T: Encodable>(_ value: T, to name: String) throws {
        try write(PropertyListEncoder().encode(value),to:name)
    }
    func write(_ data: Data, to name: String) throws {
        try secureFolder(folder)
        let url = folder.appendingPathComponent(name)
        try data.write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
}

struct Preferences: Codable {
    var widgetIP: Bool?
    var login = false
    var askedNotifications = false
    var closedHint = false
    var quitHint = false
}

// The caller supplies time and the writer, so write frequency is testable
// without a timer or a real filesystem. A failed write never advances the gate.
struct WriteGate {
    private var saved = [String:Data]()
    private var last = [String:Double]()
    private(set) var counts = [String:Int]()
    mutating func seed<T: Encodable>(_ value: T, name: String) throws {
        let encoder = PropertyListEncoder(); encoder.outputFormat = .xml
        saved[name] = try encoder.encode(value)
    }
    mutating func flush<T: Encodable>(_ value: T, name: String, time: Double, immediate: Bool,
                                     write: (Data) throws -> Void) throws {
        let encoder = PropertyListEncoder(); encoder.outputFormat = .xml
        let data = try encoder.encode(value)
        guard saved[name] != data, immediate || time-(last[name] ?? -.infinity) >= 60 else { return }
        try write(data)
        saved[name] = data; last[name] = time; counts[name,default:0] += 1
    }
}
