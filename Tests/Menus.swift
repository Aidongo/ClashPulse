import AppKit
import ObjectiveC

extension Interaction {
    static func menuTest(_ mode: String) {
        let app = NSApplication.shared
        let background = mode == "--test-refresh" || mode == "--register-widget"
        let notifications = NotificationCenter.default
        var requestedExit = false
        var becameActive = false
        var regular = false
        let poll = Timer.scheduledTimer(withTimeInterval:0.02,repeats:true) { _ in
            MainActor.assumeIsolated {
                if app.activationPolicy() == .regular { regular = true }
                if app.isActive { becameActive = true }
            }
        }
        _ = notifications.addObserver(forName:NSApplication.willTerminateNotification,object:app,queue:.main) { _ in
            MainActor.assumeIsolated {
                poll.invalidate()
                if background {
                    check(!regular && !becameActive && app.activationPolicy() == .accessory,"background activation")
                    check(app.windows.allSatisfy { !($0 is DashboardWindow) },"no dashboard")
                    print("PASS accessory without activation",mode)
                } else {
                    check(requestedExit,"unexpected exit")
                    print("PASS application termination",mode)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { check(false,"app did not terminate") }
        if mode == "--test-refresh" {
            DispatchQueue.main.async {
                (app.delegate as! App).application(app,open:[Destination.refresh.url])
            }
        }
        if !background {
            Timer.scheduledTimer(withTimeInterval:1.2,repeats:false) { _ in MainActor.assumeIsolated {
                let session = CGSessionCopyCurrentDictionary() as? [String:Any]
                let locked = session?["CGSSessionScreenIsLocked"] as? Bool == true
                guard let window = app.windows.compactMap({ $0 as? DashboardWindow }).first, let menu = app.mainMenu else {
                    check(false,"dashboard key window and main menu"); return
                }
                check(app.activationPolicy() == .regular,"foreground policy")
                if locked {
                    print("SKIP visible menu and focus: locked session")
                } else {
                    check(window.isKeyWindow && NSRunningApplication.current.ownsMenuBar,"key window owns system menu bar")
                    print("PASS key window and system menu bar ownership")
                }
                let titles = menu.items.map { $0.title }
                check(["文件","编辑","窗口"].allSatisfy(titles.contains),"Chinese menu titles")
                let commands = menu.items.flatMap { $0.submenu?.items ?? [] }
                for name in ["关于 Clash Pulse","隐藏 Clash Pulse","退出 Clash Pulse","关闭窗口","最小化","缩放","剪切","拷贝","粘贴","全选"] {
                    check(commands.contains { $0.title == name },"menu "+name)
                }
                print("PASS regular application and Chinese menus")
                @MainActor func command(_ letter: String,_ code: UInt16) {
                    let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,
                        timestamp:uptime(),windowNumber:window.windowNumber,context:nil,characters:letter,
                        charactersIgnoringModifiers:letter,isARepeat:false,keyCode:code)!
                    if locked {
                        // The login window owns the responder chain when locked.
                        // Test the menu action on our own controls in isolation.
                        let item = commands.first { $0.keyEquivalent == letter }!
                        let target: AnyObject
                        switch letter {
                        case "m","w": target = window
                        case "q": target = app
                        default: target = window.firstResponder!
                        }
                        item.target = target
                        defer { item.target = nil }
                        check(menu.performKeyEquivalent(with:event),"local menu Cmd-"+letter)
                    } else {
                        NSApp.sendEvent(event)
                    }
                }
                if mode == "--test-quit" {
                    requestedExit = true
                    command("q",12)
                    return
                }
                let model = (app.delegate as! App).monitor
                model.showAdd()
                runLoop(0.2)
                testEditing(window,command)
                print("PASS Cmd-A/C/V in add")
                model.escape()
                model.toggleDetails()
                runLoop(0.2)
                let host = window.contentView!.subviews.first as! DashboardHost
                func click(_ type: NSEvent.EventType) -> NSEvent {
                    NSEvent.mouseEvent(with:type,location:NSPoint(x:966,y:window.frame.height-77),modifierFlags:[],
                        timestamp:uptime(),windowNumber:window.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1)!
                }
                NSApp.postEvent(click(.leftMouseUp),atStart:true)
                host.mouseDown(with:click(.leftMouseDown))
                runLoop(0.15)
                testEditing(window,command)
                print("PASS Cmd-A/C/V in add and details search")
                command("m",46)
                runLoop(0.55)
                check(window.isMiniaturized,"Cmd-M")
                window.deminiaturize(nil)
                runLoop(0.55)
                check(!window.isMiniaturized && (locked || window.isKeyWindow),"deminiaturize")
                print("PASS Cmd-M and restore")
                requestedExit = true
                command("w",13)
            }}
        }
        App.main()
    }

    // Run the actual AppKit copy and paste actions on a process-private board.
    // Avoid overwriting the user's clipboard or reading any external content.
    static func testEditing(_ window: NSWindow, _ command: (String,UInt16) -> Void) {
        guard let editor = window.firstResponder as? NSTextView else { check(false,"text responder"); return }
        let board = NSPasteboard.withUniqueName()
        let method = class_getClassMethod(NSPasteboard.self,NSSelectorFromString("generalPasteboard"))!
        let getter: @convention(block) (AnyObject) -> NSPasteboard = { _ in board }
        let replacement = imp_implementationWithBlock(getter)
        let original = method_setImplementation(method,replacement)
        defer {
            method_setImplementation(method,original)
            imp_removeBlock(replacement)
            board.releaseGlobally()
        }
        check(NSPasteboard.general === board,"private pasteboard")
        let text = "sample.example"
        editor.insertText(text,replacementRange:NSRange(location:NSNotFound,length:0))
        command("a",0)
        check(editor.selectedRange().length == text.utf16.count,"Cmd-A")
        command("c",8)
        check(board.string(forType:.string) == text,"Cmd-C")
        editor.setSelectedRange(NSRange(location:text.utf16.count,length:0))
        command("v",9)
        check(editor.string == text+text,"Cmd-V")
    }
}
