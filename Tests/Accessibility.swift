import AppKit
import SwiftUI
import ApplicationServices

extension Interaction {
    static func accessibility() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1140,height:740),
                              styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let model = Demo.model("wide")
        let host = DashboardHost(rootView:Dashboard(model:model))
        window.contentView = host
        window.setContentSize(NSSize(width:1140,height:740))
        window.center()
        window.makeKeyAndOrderFront(nil)
        check(Motion.transition(reduced:true) == nil && Motion.transition(reduced:false) != nil,"reduce motion")
        // An AX query activates SwiftUI's lazy tree. Traverse the actual local
        // hosting view to avoid resolving window proxies back to the app.
        DispatchQueue.global().asyncAfter(deadline:.now()+0.25) {
            let ownApp = AXUIElementCreateApplication(getpid())
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(ownApp,"AXWindows" as CFString,&value)
            AXUIElementCopyAttributeValue(ownApp,"AXChildren" as CFString,&value)
        }
        func labels(_ item: Any, depth: Int = 0) -> [String] {
            guard depth < 20, let element = item as? NSObject else { return [] }
            // SwiftUI accessibility nodes expose the AppKit selectors without
            // declaring conformance to the optional Objective-C protocol.
            func field(_ name: String) -> Any? {
                let selector = NSSelectorFromString(name)
                guard element.responds(to:selector) else { return nil }
                return element.perform(selector)?.takeUnretainedValue()
            }
            var names = ["accessibilityLabel","accessibilityTitle","accessibilityHelp","accessibilityValue"]
                .compactMap { field($0) as? String }
            for child in field("accessibilityChildren") as? [Any] ?? [] { names += labels(child,depth:depth+1) }
            return names
        }
        let required = ["连接明细","测速","添加关注","下载","上传",model.traffic.displayName("Terminal"),"直连","拦截","超长名称展示效果","truncation-and-tooltip.example"]
        DispatchQueue.main.asyncAfter(deadline:.now()+0.9) {
            host.layoutSubtreeIfNeeded()
            let children = host.accessibilityChildren() ?? []
            let names = children.flatMap { labels($0) }
            let missing = required.indices.filter { i in !names.contains { $0.contains(required[i]) } }
            check(missing.isEmpty,"accessibility \(names.count) strings missing \(missing)")
            model.toggleDetails()
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                host.layoutSubtreeIfNeeded()
                let details = (host.accessibilityChildren() ?? []).flatMap { labels($0) }
                check(details.contains("按应用排序"),"accessible app sort while icon hidden")
                check(details.contains { $0.contains(model.traffic.displayName("Photos")) },"localized details")
                print("PASS macOS AX 8 labels, 2 full tooltips, app sort, localized details and reduced motion policy")
                let cases = [
                    ("add",["应用或域名","GPT，ChatGPT 和相关域名","关闭添加"]),
                    ("item",["以现在为准","选择其他基准","包含","更多操作"]),
                    ("set",["现在","基准","更改基准","关窗后也提醒","走错时提醒"]),
                    ("base",["返回 GPT","现在的 IP","现在的节点","其他节点","输入 IP","不设基准"]),
                    ("nodes",["返回 基准","直连",Demo.japan]),
                    ("mem",["加入成员","chat.example","含子域名","移除 chat.example"]),
                    ("join",["返回","加入成员搜索"]),
                    ("denied",["系统通知未开启","去开启系统通知"]),
                    ("login-off",["关窗后也提醒"]),
                    ("missing",["基准节点已不存在"]),
                    ("muted",["今天已静音"]),
                    ("unknown",["不确定"]),
                    ("long",["2001:db8:1234:5678:90ab:cdef:1234:5678"]),
                    ("recommended",["常用节点","近 7 天占 92%"]),
                    ("browser",["浏览器打开的所有网页都会算进这一组"]),
                    ("recent",["最近走错"])
                ]
                @MainActor func verify(_ index:Int) {
                    guard index < cases.count else {
                        print("PASS B6 B7 native AX rows and actions for seven pages, permissions, mute, missing, IPv6, recommendation and browser warning")
                        NSApp.terminate(nil); return
                    }
                    let (state,required) = cases[index]
                    host.rootView = Dashboard(model:Demo32.model(state))
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
                        host.layoutSubtreeIfNeeded()
                        let names = (host.accessibilityChildren() ?? []).flatMap { labels($0) }
                        let absent = required.filter { text in !names.contains { $0.contains(text) } }
                        check(absent.isEmpty,"B7 AX "+state+" missing "+absent.joined(separator:","))
                        if state == "login-off" { check(!names.contains(where:{$0.contains("随开机启动")}),"B6 login-off text") }
                        verify(index+1)
                    }
                }
                verify(0)
            }
        }
        app.run()
    }
}
