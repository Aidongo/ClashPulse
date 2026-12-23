import AppKit
import SwiftUI
import WidgetKit

@main @MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    #if PERFORMANCE
    private let monitor = Monitor()
    #else
    private lazy var monitor = Monitor(file:.local,initial:Detection.publicTraceHost)
    #endif
    private var window: NSWindow?
    private var keyboard: Any?
    private var ready = false
    private var pending: Destination?
    private var backgroundRefresh = false

    static func main() {
        umask(0o077)
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        ready = true
        if CommandLine.arguments.contains("--register-widget") { route(.refresh); return }
        if let pending { route(pending); return }
        // Let launch-time URL delivery win over a normal dock launch.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
            if !self.backgroundRefresh && self.window == nil { self.show() }
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        if let target = urls.compactMap(Destination.init).first { route(target) }
    }
    private func reload() {
        WidgetCenter.shared.reloadTimelines(ofKind:widgetKind)
    }
    private func route(_ target: Destination) {
        guard ready else { pending = target; return }
        if target == .refresh {
            reload()
            guard window == nil else { return }
            backgroundRefresh = true
            DispatchQueue.main.asyncAfter(deadline:.now()+1) {
                if self.window == nil { NSApp.terminate(nil) }
            }
            return
        }
        backgroundRefresh = false
        if monitor.details { monitor.toggleDetails() }
        monitor.adding = false
        monitor.resetInspection()
        monitor.focus = target.focus(in:monitor.watches)
        show()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !backgroundRefresh { show() }
        return false
    }
    private func show() {
        guard ready else { return }
        if window == nil {
            let w = DashboardWindow(model:monitor)
            w.title = "Clash Pulse"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.titlebarSeparatorStyle = .none
            w.appearance = NSAppearance(named:.darkAqua)
            w.isReleasedWhenClosed = false
            w.isRestorable = false
            w.delegate = self
            w.backgroundColor = NSColor(Ink.bg)
            w.center()
            window = w
            reload()
            keyboard = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                return self.monitor.handle(event) ? nil : event
            }
        }
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
        monitor.start()
        #if PERFORMANCE
        DispatchQueue.main.asyncAfter(deadline:.now()+605) {
            print("sample window seconds",Int(self.monitor.traffic.now-(self.monitor.traffic.history.points.first?.time ?? self.monitor.traffic.now)))
            self.window?.performClose(nil)
        }
        #endif
    }
    func windowWillClose(_ notification: Notification) {
        if let keyboard { NSEvent.removeMonitor(keyboard) }
        monitor.stop()
        reload()
        window = nil
        NSApp.terminate(nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
