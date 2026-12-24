import AppKit
import SwiftUI
import WidgetKit
import ServiceManagement
import Carbon
import Network

#if !INTERACTION
@main
#endif
@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    #if INTERACTION
    let monitor = Monitor(source:{ Sample(downloadTotal:0,uploadTotal:0,connections:[]) })
    #elseif PERFORMANCE
    private let performanceFolder = URL(fileURLWithPath:".build/performance-data-"+UUID().uuidString,isDirectory:true)
    private lazy var monitor: Monitor = {
        var samples = 0.0
        return Monitor(file:WatchFile(url:performanceFolder.appendingPathComponent("watches.plist")),source:{
            samples += 1
            let flow = Connection(id:"performance",metadata:.init(host:"performance.example",process:"Fixture"),download:samples*4096,upload:samples*1024,chains:["虚构节点"])
            return Sample(downloadTotal:flow.download,uploadTotal:flow.upload,connections:[flow])
        },systemEffects:false)
    }()
    private var measuredRejections = 0
    private let performanceStarted = uptime()
    private var performanceWarmup: (draws: Int,reloads: Int)?
    #else
    private lazy var monitor = Monitor(file:.local,initial:Detection.publicTraceHost)
    #endif
    private var window: NSWindow?
    private var keyboard: Any?
    private var ready = false
    private var pending: Destination?
    private var backgroundRefresh = false
    private var monitoring = false
    private var status: NSStatusItem?
    private var statusAppearance: NSKeyValueObservation?
    private var popover: NSPopover?
    private var pathMonitor: NWPathMonitor?
    private var hadNetwork = false
    private var lastWrong: Bool?
    private var lastOnline: Bool?
    private var lastIcon: IconContent?
    private struct IconContent: Equatable { let wrong, dark: Bool }
    // Compare only the six rows the extension will render. Route history,
    // notification metadata and unused watch fields need no timeline reload.
    private struct WidgetRow:Equatable {
        let id, name:String
        let app, icon, code, previous, ip:String?
        let group, wrong, missing, inactive:Bool
        init(_ item:Activity.Item,showIP:Bool) {
            id = item.id; name = item.name; app = item.app; icon = item.icon
            code = item.codes.first?.nonempty
            previous = item.wrong ? item.previous : nil
            ip = showIP ? item.ip : nil
            group = item.group; wrong = item.wrong; missing = item.missing; inactive = item.inactive
        }
    }
    private struct WidgetContent:Equatable {
        let online:Bool
        let rows:[WidgetRow]
        let ledgerID:String?
        let running:Bool?
        let showIP:Bool
    }
    private var widgetContent:WidgetContent?
    private var widgetRefreshQueued = false
    #if INTERACTION || PERFORMANCE
    private(set) var statusDrawCount = 0
    private(set) var widgetReloadCount = 0
    #endif
    private let reopenName = Notification.Name((Bundle.main.bundleIdentifier ?? "local.ClashPulse")+".open")
    private var preparing: Bool { CommandLine.arguments.contains("--prepare-update") }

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
        #if INTERACTION
        if CommandLine.arguments.contains("--test-login-register") {
            do { try SMAppService.mainApp.register(); print("PASS local login register",SMAppService.mainApp.status.rawValue) }
            catch { print("FAIL local login register",(error as NSError).domain,(error as NSError).code); exit(1) }
            NSApp.terminate(nil); return
        }
        #endif
        if preparing {
            let state = SMAppService.mainApp.status
            if state == .notFound || state == .notRegistered { NSApp.terminate(nil); return }
            SMAppService.mainApp.unregister { error in
                if let error { print("注销登记失败",(error as NSError).domain,(error as NSError).code) }
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        if CommandLine.arguments.contains("--ledger-check") {
            if let ledger = LedgerStore.host.load() {
                let date = ledger.timestamp ?? Date()
                var projected = ledger
                let day = projected.update(nil,at:date)
                let receipt = LedgerReceipt(source:"main",ledgerID:ledger.ledgerID ?? "legacy",baseline:ledger.timestamp,
                                            observed:date,download:day.download,upload:day.upload)
                let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
                if let data = try? encoder.encode(receipt), let text = String(data:data,encoding:.utf8) { print(text) }
            } else { print("主程序账本尚不存在") }
            NSApp.terminate(nil); return
        }
        let login = CommandLine.arguments.contains("--background") || CommandLine.arguments.contains("--background-performance") ||
            NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword:keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier:id).contains(where:{$0.processIdentifier != getpid()}) {
            if !login { DistributedNotificationCenter.default().postNotificationName(reopenName,object:nil,userInfo:nil,deliverImmediately:true) }
            NSApp.terminate(nil); return
        }
        monitoring = true
        #if PERFORMANCE
        monitor.watches = [Watch(id:.group("performance"),groupName:"性能测试组",members:[.host("performance.example")],expected:.node("虚构节点"))]
        DispatchQueue.main.asyncAfter(deadline:.now()+5) {
            self.performanceWarmup = (self.statusDrawCount,self.widgetReloadCount)
        }
        if CommandLine.arguments.contains("--background-performance") {
            DispatchQueue.main.asyncAfter(deadline:.now()+(CommandLine.arguments.contains("--quick-performance") ? 75 : CommandLine.arguments.contains("--ten-minute-performance") ? 605 : 1805)) {
                print("background samples",self.monitor.pollCount,"probes",self.monitor.probeCount,"chart points",self.monitor.traffic.history.points.count)
                NSApp.terminate(nil)
            }
        }
        #endif
        monitor.surface(dashboard:false,panel:false)
        monitor.system.open = { [weak self] token in self?.route(.watch(token)) }
        monitor.system.mute = { [weak self] token in
            guard let self else { return }
            if self.window == nil { self.backgroundRefresh = true }
            self.monitor.mute(token)
        }
        monitor.onChange = { [weak self] in self?.updateStatus() }
        monitor.refreshWidgets = { [weak self] in self?.reload() }
        monitor.system.refreshLogin()
        installStatus()
        #if !PERFORMANCE
        // Real path and wake events reset the flow meter. A constant synthetic
        // workload must not receive those events from the host machine.
        observeSystem()
        #endif
        monitor.start()
        if login { backgroundRefresh = true; return }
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
    private func reload(immediate: Bool = false) {
        if immediate { refreshWidgets(); return }
        guard !widgetRefreshQueued else { return }
        widgetRefreshQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.widgetRefreshQueued = false
            self.refreshWidgets()
        }
    }
    private func refreshWidgets() {
        let online = monitor.traffic.online
        let sample = online ? Sample(downloadTotal:0,uploadTotal:0,connections:monitor.traffic.rows.map(\.connection)) : nil
        let snapshot = Activity.snapshot(sample,day:monitor.day,watches:monitor.watches,records:monitor.routing.records)
        let showIP = monitor.system.preferences.widgetIP ?? true
        let content = WidgetContent(online:online,rows:snapshot.items.map { WidgetRow($0,showIP:showIP) },
                                    ledgerID:monitor.ledger.ledgerID,running:monitor.ledger.running,showIP:showIP)
        guard content != widgetContent else { return }
        #if PERFORMANCE
        print("widget display changed",Int(uptime()-performanceStarted),
              "online",content.online,"running",content.running == true,
              "inactive",content.rows.filter(\.inactive).count,
              "alerts",content.rows.filter(\.wrong).count)
        #endif
        widgetContent = content
        #if INTERACTION || PERFORMANCE
        widgetReloadCount += 1
        #endif
        #if !INTERACTION && !PERFORMANCE
        WidgetCenter.shared.reloadTimelines(ofKind:widgetKind)
        #endif
    }
    private func route(_ target: Destination) {
        guard ready else { pending = target; return }
        if target == .refresh {
            reload()
            guard window == nil else { return }
            backgroundRefresh = true
            return
        }
        backgroundRefresh = false
        if monitor.details { monitor.toggleDetails() }
        monitor.resetInspection()
        if target == .add { monitor.navigate(.add) }
        else if let focus = target.focus(in:monitor.watches), case .item(let id) = focus { monitor.navigate(.item(id)) }
        else { monitor.navigate(.apps) }
        show()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        backgroundRefresh = false
        show()
        return false
    }
    private func show() {
        guard ready else { return }
        popover?.close()
        monitor.surface(dashboard:true,panel:false)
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
        DispatchQueue.main.asyncAfter(deadline:.now()+(CommandLine.arguments.contains("--quick-performance") ? 75 : 605)) {
            self.measuredRejections = self.monitor.stream?.buffer?.snapshot().1.reduce(0) { $0+$1.count } ?? 0
            print("sample window seconds",Int(self.monitor.traffic.now-(self.monitor.traffic.history.points.first?.time ?? self.monitor.traffic.now)))
            self.window?.performClose(nil)
            if !CommandLine.arguments.contains("--background-performance") { NSApp.terminate(nil) }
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
        let clear = app.addItem(withTitle:"清除数据…",action:#selector(clearData),keyEquivalent:"")
        clear.target = self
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
        let display = submenu("显示")
        let ip = display.addItem(withTitle:"在组件中显示 IP",action:#selector(toggleIP(_:)),keyEquivalent:"")
        ip.state = (monitor.system.preferences.widgetIP ?? true) ? .on : .off
        ip.target = self
        let windows = submenu("窗口")
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.mainMenu = bar
        NSApp.windowsMenu = windows
    }
    @objc func toggleIP(_ sender:NSMenuItem) {
        let enabled = !(monitor.system.preferences.widgetIP ?? true)
        monitor.system.preferences.widgetIP = enabled
        monitor.system.save()
        sender.state = enabled ? .on : .off
        reload(immediate:true)
    }
    func windowWillClose(_ notification: Notification) {
        if let keyboard { NSEvent.removeMonitor(keyboard); self.keyboard = nil }
        window?.contentView = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
        monitor.surface(dashboard:false,panel:false)
        if !monitor.system.preferences.closedHint {
            monitor.system.preferences.closedHint = true; monitor.system.save()
            #if !INTERACTION && !PERFORMANCE
            showPanel(hint:true)
            DispatchQueue.main.asyncAfter(deadline:.now()+3) { self.popover?.close() }
            #endif
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard monitoring, monitor.watches.contains(where:{$0.expected != nil}), !monitor.system.preferences.quitHint else { return .terminateNow }
        monitor.system.preferences.quitHint = true; monitor.system.save()
        #if INTERACTION || PERFORMANCE
        return .terminateNow
        #else
        let alert = NSAlert()
        alert.messageText = "退出后不再提醒"
        alert.informativeText = "只关窗口仍会在菜单栏继续监测。"
        alert.addButton(withTitle:"只关窗口"); alert.addButton(withTitle:"退出")
        if alert.runModal() == .alertFirstButtonReturn { window?.performClose(nil); return .terminateCancel }
        return .terminateNow
        #endif
    }
    func applicationWillTerminate(_ notification: Notification) {
        #if PERFORMANCE
        let stableDraws = statusDrawCount-(performanceWarmup?.draws ?? statusDrawCount)
        let stableReloads = widgetReloadCount-(performanceWarmup?.reloads ?? widgetReloadCount)
        #endif
        if monitoring { monitor.stop(); reload(immediate:true) }
        pathMonitor?.cancel()
        #if PERFORMANCE
        print("persisted writes",monitor.writes.counts)
        var usage = rusage(); getrusage(RUSAGE_SELF,&usage)
        let cpu = Double(usage.ru_utime.tv_sec+usage.ru_stime.tv_sec)+Double(usage.ru_utime.tv_usec+usage.ru_stime.tv_usec)/1_000_000
        let result: [String:Any] = ["duration_seconds":uptime()-performanceStarted,"cpu_seconds":cpu,
            "status_visible":status?.isVisible == true,"status_draws":statusDrawCount,"widget_reloads":widgetReloadCount,
            "stream_rejections":measuredRejections,"stable_draws":stableDraws,"stable_reloads":stableReloads,
            "polls":monitor.pollCount,"probes":monitor.probeCount,"synthetic":true]
        if let data = try? JSONSerialization.data(withJSONObject:result,options:.sortedKeys),let text = String(data:data,encoding:.utf8) { print("PERFORMANCE "+text) }
        try? FileManager.default.removeItem(at:performanceFolder)
        #endif
        if let status { NSStatusBar.system.removeStatusItem(status) }
    }
    private func installStatus() {
        let status = NSStatusBar.system.statusItem(withLength:28)
        self.status = status
        #if PERFORMANCE
        status.isVisible = CommandLine.arguments.contains("--visible-status-performance")
        #elseif INTERACTION
        status.isVisible = false
        #endif
        statusAppearance = status.button?.observe(\.effectiveAppearance,options:[.new]) { [weak self] _,_ in
            Task { @MainActor [weak self] in self?.updateStatus() }
        }
        status.button?.target = self; status.button?.action = #selector(togglePanel)
        status.button?.setAccessibilityLabel("Clash Pulse")
        updateStatus()
    }
    private func updateStatus() {
        let wrong = monitor.routing.results.values.contains { $0.alert || $0.status == .missing }
        let online = monitor.traffic.online
        let changed = wrong != lastWrong || online != lastOnline
        lastWrong = wrong; lastOnline = online
        if let button = status?.button {
            // Template icons let the menu bar choose their color. Only the
            // red version depends on appearance; cache before touching AppKit
            // because assigning an image can notify effectiveAppearance again.
            let icon = IconContent(wrong:wrong && online,dark:wrong && online && button.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua)
            let alpha = online ? 1.0 : 0.35
            #if INTERACTION || PERFORMANCE
            let tip = "Clash Pulse 测试"
            #else
            let tip = !online ? "Clash Pulse · 无法监测" : wrong ? "Clash Pulse · 走错出口" : "Clash Pulse"
            #endif
            #if INTERACTION || PERFORMANCE
            if icon != lastIcon || button.alphaValue != alpha || button.toolTip != tip { statusDrawCount += 1 }
            #endif
            if icon != lastIcon {
                lastIcon = icon
                button.image = StatusIcon.image(wrong:icon.wrong,appearance:button.effectiveAppearance)
            }
            if button.alphaValue != alpha { button.alphaValue = alpha }
            if button.toolTip != tip { button.toolTip = tip }
            if button.accessibilityLabel() != tip { button.setAccessibilityLabel(tip) }
        }
        if changed { reload() }
    }
    #if INTERACTION
    func statusFixture(wrong: Bool, online: Bool) {
        monitor.traffic.online = online
        let watch = Watch(id:.group("status-test"),groupName:"测试组",members:[.host("status.example")],expected:.node("测试基准"))
        let flow = Connection(id:"status-test",metadata:.init(host:"status.example",process:"Fixture"),download:1,upload:0,chains:[wrong ? "测试走错" : "测试基准"])
        monitor.watches = [watch]
        monitor.routing.update(watches:[watch],flows:[flow],online:online,nodes:nil,measurements:[],time:0,date:Date(),calendar:.current)
        if status == nil { installStatus(); status?.isVisible = true }
        else { updateStatus() }
    }
    var statusButton: NSStatusBarButton? { status?.button }
    var testStatusVisible: Bool { status?.isVisible == true }
    func testWidgetRefresh() { reload() }
    func removeTestStatus() {
        statusAppearance = nil
        if let status { NSStatusBar.system.removeStatusItem(status) }
        status = nil
    }
    #endif
    @objc private func togglePanel() {
        if popover?.isShown == true { popover?.close() }
        else { showPanel() }
    }
    private func showPanel(hint: Bool = false) {
        guard let button = status?.button else { return }
        let popover = NSPopover()
        popover.behavior = .transient; popover.animates = false; popover.delegate = self
        popover.contentViewController = NSHostingController(rootView:PulsePanel(model:monitor,system:monitor.system,
            open:{ [weak self] in self?.show() },quit:{ NSApp.terminate(nil) },hint:hint))
        self.popover = popover
        monitor.system.refreshLogin(); monitor.system.refreshPermission()
        monitor.surface(dashboard:window != nil,panel:true)
        popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    func popoverDidClose(_ notification: Notification) {
        popover?.contentViewController = nil
        popover = nil
        monitor.surface(dashboard:window != nil,panel:false)
    }
    @objc private func reopen() { show() }
    @objc private func clearData() {
        let alert = NSAlert()
        alert.messageText = "清除本地数据"
        alert.informativeText = "清除使用记录会保留组和基准；全部清除会一并删除关注项和组。"
        alert.addButton(withTitle:"取消"); alert.addButton(withTitle:"清除使用记录"); alert.addButton(withTitle:"全部清除")
        let answer = alert.runModal()
        if answer == .alertSecondButtonReturn || answer == .alertThirdButtonReturn {
            monitor.clear(all:answer == .alertThirdButtonReturn); reload()
        }
    }
    private func observeSystem() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.monitor.sleeping = true; self?.monitor.reschedule() }
        }
        center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.monitor.sleeping = false; self?.monitor.settle(); self?.monitor.reschedule() }
        }
        for (name,locked) in [("com.apple.screenIsLocked",true),("com.apple.screenIsUnlocked",false)] {
            DistributedNotificationCenter.default().addObserver(forName:Notification.Name(name),object:nil,queue:.main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updatePower(locked:locked) }
            }
        }
        NotificationCenter.default.addObserver(forName:.NSProcessInfoPowerStateDidChange,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePower() }
        }
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(reopen),name:reopenName,object:nil)
        updatePower()
        let paths = NWPathMonitor(); pathMonitor = paths
        paths.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.hadNetwork { self.monitor.settle() }
                self.hadNetwork = true
            }
        }
        paths.start(queue:DispatchQueue(label:"ClashPulse.network",qos:.utility))
    }
    private var locked = (CGSessionCopyCurrentDictionary() as? [String:Any])?["CGSSessionScreenIsLocked"] as? Bool == true
    private func updatePower(locked: Bool? = nil) {
        if let locked { self.locked = locked }
        #if PERFORMANCE
        // Measure the regular 10-second background workload even if the screen
        // is locked; the production policy is tested separately with fixtures.
        monitor.reduced = false
        #else
        monitor.reduced = self.locked || ProcessInfo.processInfo.isLowPowerModeEnabled
        #endif
        monitor.reschedule()
    }
}
