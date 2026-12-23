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
            guard depth < 12, let element = item as? NSObject else { return [] }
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
                NSApp.terminate(nil)
            }
        }
        app.run()
    }
}
