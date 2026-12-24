import AppKit
import Security

struct Signature {
    var team: String?
    var identifier: String?
    static func read(_ path: String) -> Self {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath:path) as CFURL,[],&code) == errSecSuccess,
              let code else { return Self() }
        let local = SecCSFlags(rawValue:kSecCSBasicValidateOnly | SecCSFlags.noNetworkAccess.rawValue)
        // Only collect local display metadata. This is not a trust decision.
        _ = SecStaticCodeCheckValidity(code,local,nil)
        guard SecCodeCopySigningInformation(code,SecCSFlags(rawValue:kSecCSSigningInformation),&info) == errSecSuccess,
              let fields = info as? [String:Any] else { return Self() }
        return Self(team:fields[kSecCodeInfoTeamIdentifier as String] as? String,
                    identifier:fields[kSecCodeInfoIdentifier as String] as? String)
    }
}

struct InstalledApp {
    var path: String
    var signature: Signature
    var name: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    static func match(_ target: Signature, in apps: [Self]) -> Self? {
        guard let team = target.team, !team.isEmpty else { return nil }
        let possible = apps.filter { $0.signature.team == team }
        guard possible.count != 1 else { return possible.first }
        let id = target.identifier?.lowercased() ?? ""
        var best: Self?
        var high = -1
        for app in possible {
            let candidate = app.signature.identifier?.lowercased() ?? ""
            let score = candidate == id && !id.isEmpty ? Int.max : zip(id,candidate).prefix { $0 == $1 }.count
            if score > high { high = score; best = app }
            else if score == high { best = nil }
        }
        return best
    }
    static func declaresIcon(_ path: String) -> Bool {
        guard path.hasSuffix(".app"), let info = Bundle(path:path)?.infoDictionary else { return false }
        for key in ["CFBundleIconFile","CFBundleIconName"] {
            if let value = info[key] as? String, !value.isEmpty { return true }
        }
        return info["CFBundleIcons"] != nil
    }

    static func acceptsRunningApp(_ path: String, accessory: Bool) -> Bool {
        // Hidden background helpers are not independently installed apps.
        path.hasSuffix(".app") && !path.contains(".app/") && !(accessory && path.contains("/."))
    }

    static func paths() -> [String] {
        let files = FileManager.default
        var paths = Set<String>()
        func visit(_ directory: URL, depth: Int) {
            let keys: Set<URLResourceKey> = [.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]
            guard let entries = try? files.contentsOfDirectory(at:directory,includingPropertiesForKeys:Array(keys),
                                                               options:.skipsHiddenFiles) else { return }
            for url in entries {
                if url.pathExtension.lowercased() == "app" { paths.insert(url.path); continue }
                guard depth > 0, let flags = try? url.resourceValues(forKeys:keys),
                      flags.isDirectory == true, flags.isSymbolicLink != true, flags.isPackage != true else { continue }
                visit(url,depth:depth-1)
            }
        }
        for root in files.urls(for:.applicationDirectory,in:[.localDomainMask,.userDomainMask,.systemDomainMask]) {
            visit(root,depth:2)
        }
        visit(URL(fileURLWithPath:"/Library/Application Support"),depth:1)
        #if !WIDGET
        for app in NSWorkspace.shared.runningApplications {
            if let path = app.bundleURL?.path, acceptsRunningApp(path,accessory:app.activationPolicy != .regular) {
                paths.insert(path)
            }
        }
        #endif
        return paths.sorted()
    }
    static func inventory() -> [Self] {
        paths().compactMap { path -> Self? in
            guard declaresIcon(path) else { return nil }
            let sign = Signature.read(path)
            guard sign.team != nil else { return nil }
            return Self(path:path,signature:sign)
        }
    }
}

// Called only on the sampling queue. A resolver belongs to one process and
// never writes the index, signing identifiers or paths to disk.
final class IdentityResolver {
    struct Result {
        let name: String
        let icon: String?
    }
    private var cache = [String:Result]()
    private var signatures = [String:Signature]()
    private var apps: [InstalledApp]?
    private let indexing = DispatchGroup()
    private let resolutionLock = NSLock()
    func whenReady(_ callback: @escaping () -> Void) {
        indexing.notify(queue:.main,execute:callback)
    }

    init() {
        indexing.enter()
        DispatchQueue.global(qos:.utility).async {
            self.apps = InstalledApp.inventory()
            self.indexing.leave()
        }
    }

    static func readable(_ name: String, signature: Signature, related: InstalledApp?) -> String {
        let version = !name.isEmpty && name.allSatisfy { $0.isNumber || $0 == "." }
        let identifier = name.split(separator:".").count >= 3
        guard version || identifier else { return name }
        if version, let suffix = signature.identifier?.split(separator:".").last,
           suffix.contains(where:\.isLetter) {
            return suffix.replacingOccurrences(of:"-",with:" ").capitalized
        }
        if let app = related { return app.name }
        let parts = (signature.identifier ?? name).split(separator:".")
        return parts.suffix(2).joined(separator:" ").replacingOccurrences(of:"-",with:" ").capitalized
    }

    func resolve(_ c: Connection, waitForApps: Bool) -> Result {
        guard let path = c.metadata.processPath?.nonempty, path.hasPrefix("/") else {
            return Result(name:c.process,icon:nil)
        }
        let key = c.bundlePath ?? path
        if let result = cache[key] { return result }
        let result: Result
        if let bundle = c.bundlePath, InstalledApp.declaresIcon(bundle) {
            result = Result(name:c.process,icon:bundle)
        } else {
            let sign = signatures[key] ?? Signature.read(key)
            signatures[key] = sign
            if sign.team != nil && indexing.wait(timeout:waitForApps ? .distantFuture : .now()) == .timedOut {
                return Result(name:Self.readable(c.process,signature:sign,related:nil),
                              icon:c.bundlePath == nil ? path : nil)
            }
            let match = sign.team == nil ? nil : InstalledApp.match(sign,in:apps ?? [])
            let name = Self.readable(c.process,signature:sign,related:match)
            result = Result(name:name,icon:match?.path ?? (c.bundlePath == nil ? path : nil))
        }
        cache[key] = result
        return result
    }
    func enrich(_ sample: Sample, waitForApps: Bool = true) -> Sample {
        resolutionLock.lock()
        defer { resolutionLock.unlock() }
        var enriched = sample
        enriched.connections = sample.rows.map { row in
            var copy = row
            let result = resolve(row,waitForApps:waitForApps)
            copy.resolvedName = result.name
            copy.resolvedIcon = result.icon
            return copy
        }
        return enriched
    }
}

enum AppNames {
    static let index:[String:String] = {
        var result = [String:String]()
        for path in InstalledApp.paths() {
            let url = URL(fileURLWithPath:path)
            let raw = url.deletingPathExtension().lastPathComponent
            let local = FileManager.default.displayName(atPath:path)
            for key in [raw,local,Bundle(url:url)?.bundleIdentifier ?? ""] where !key.isEmpty {
                result[key.lowercased()] = path
            }
        }
        return result
    }()
}
