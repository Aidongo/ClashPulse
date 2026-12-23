import AppKit
import SwiftUI

@main struct Interaction {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let fixture = #"{"downloadTotal":3000,"uploadTotal":400,"connections":[{"id":"a","metadata":{"host":"docs.example.invalid","process":"示例浏览器","network":"tcp","destinationPort":"443"},"chains":["示例节点","自动选择"],"rule":"DomainSuffix","download":61440,"upload":3200},{"id":"b","metadata":{"host":"test.example.invalid","network":"udp","destinationPort":"53"},"chains":["DIRECT"],"rule":"Match","download":1500,"upload":892}]}"#
        let model = Monitor()
        let data = try JSONDecoder().decode(Sample.self,from:Data(fixture.utf8))
        model.rows = data.rows
        model.summary = Summary(date:Date(),count:2,rate:Pair(down:2333,up:500),history:[])
        let activity = Activity.snapshot(data,summary:model.summary!)
        precondition(activity.total == 2 && activity.direct == 1 && activity.udp == 1 && activity.tcp == 1)
        precondition(activity.apps.count == 2 && activity.apps.allSatisfy { $0.count == 1 })
        print("通过：大号组件的直连、协议、进程分组。")
        let host = NSHostingView(rootView:Details(model:model).background(Color(nsColor:.windowBackgroundColor)))
        let w = NSWindow(contentRect:NSRect(x:0,y:0,width:860,height:520),styleMask:.titled,backing:.buffered,defer:false)
        w.contentView = host
        w.setContentSize(NSSize(width:860,height:520))
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
        host.cacheDisplay(in:host.bounds,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/details.png"))
        print("通过：模拟连接详情视图渲染。")
    }
}
