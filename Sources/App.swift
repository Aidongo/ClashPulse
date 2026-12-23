import AppKit
import SwiftUI
import WidgetKit

@main final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = Monitor()
    private var details: NSWindow?
    private var ready = false
    static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--register-widget") {
            WidgetCenter.shared.reloadTimelines(ofKind:Summary.kind)
            WidgetCenter.shared.getCurrentConfigurations { result in
                if case .success(let configured) = result {
                    let ours = configured.filter { $0.kind == Summary.kind }
                    print("桌面和通知中心已添加的 Clash 组件数量",ours.count)
                }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+3) { NSApp.terminate(nil) }
            return
        }
        ready = true
        monitor.start()
        showConnections()
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where:{ $0.scheme == "clashpulse-local" && $0.host == "connections" }) { showConnections() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showConnections()
        return false
    }
    @objc func showConnections() {
        guard ready else { return }
        if details == nil {
            let w = NSWindow(contentRect:NSRect(x:0,y:0,width:860,height:560),
                             styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            w.title = "Clash Pulse · 本机连接"
            w.isReleasedWhenClosed = false
            w.isRestorable = false
            w.delegate = self
            w.contentView = NSHostingView(rootView:Details(model:monitor))
            w.setContentSize(NSSize(width:860,height:560))
            w.center()
            details = w
        }
        monitor.needsRows = true
        monitor.poll()
        NSApp.activate(ignoringOtherApps:true)
        details?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        monitor.needsRows = false
        monitor.rows = []
        details = nil
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
