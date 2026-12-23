import AppKit
import SwiftUI
import WidgetKit

#if !INTERACTION
@main
#endif
@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    #if INTERACTION
    let monitor = Monitor(source:{ Sample(downloadTotal:0,uploadTotal:0,connections:[]) })
    #elseif PERFORMANCE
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
        #if !INTERACTION
        WidgetCenter.shared.reloadTimelines(ofKind:widgetKind)
        #endif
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
            // Stay an agent through launch and background widget requests.
            // Promotion only belongs on the path that opens a dashboard.
            NSApp.setActivationPolicy(.regular)
            installMenus()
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
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        // Promotion to a regular app may finish after the first activation.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.12) { [weak self] in
            guard let window = self?.window, window.isVisible, !NSApp.isHidden,
                  !NSRunningApplication.current.ownsMenuBar else { return }
            if NSApp.isActive { NSApp.deactivate() }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps:true)
        }
        monitor.start()
        #if PERFORMANCE
        DispatchQueue.main.asyncAfter(deadline:.now()+605) {
            print("sample window seconds",Int(self.monitor.traffic.now-(self.monitor.traffic.history.points.first?.time ?? self.monitor.traffic.now)))
            self.window?.performClose(nil)
        }
        #endif
    }

    private func installMenus() {
        let bar = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let menu = NSMenu(title:title)
            bar.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu = menu
            return menu
        }
        let app = submenu("Clash Pulse")
        app.addItem(withTitle:"关于 Clash Pulse",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"隐藏 Clash Pulse",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(.separator())
        app.addItem(withTitle:"退出 Clash Pulse",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = submenu("文件")
        file.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = submenu("编辑")
        edit.addItem(withTitle:"撤销",action:Selector(("undo:")),keyEquivalent:"z")
        edit.addItem(withTitle:"重做",action:Selector(("redo:")),keyEquivalent:"z").keyEquivalentModifierMask = [.command,.shift]
        edit.addItem(.separator())
        edit.addItem(withTitle:"剪切",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"拷贝",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"粘贴",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"删除",action:#selector(NSText.delete(_:)),keyEquivalent:"")
        edit.addItem(withTitle:"全选",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let windows = submenu("窗口")
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.mainMenu = bar
        NSApp.windowsMenu = windows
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
