import SwiftUI
import WidgetKit
import OSLog

private struct Entry: TimelineEntry {
    let date = Date()
    let data: Activity
    var preview = false
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(data:.demo,preview:true) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview { completion(placeholder(in:context)); return }
        sample(completion)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        sample { entry in
            completion(Timeline(entries:[entry],policy:.after(Date().addingTimeInterval(900))))
        }
    }
    private func sample(_ completion:@escaping (Entry)->Void) {
        DispatchQueue.global(qos:.utility).async {
            var meter = Meter()
            guard let first = try? Sample.fetch() else {
                Logger(subsystem:"cn.arbin.ClashPulse",category:"widget").error("Local sample unavailable")
                completion(Entry(data:.unavailable))
                return
            }
            _ = meter.update(first)
            Thread.sleep(forTimeInterval:1)
            let second = try? Sample.fetch()
            guard let second else { completion(Entry(data:.unavailable)); return }
            let result = Activity.snapshot(second,summary:meter.update(second))
            Logger(subsystem:"cn.arbin.ClashPulse",category:"widget").info("Local snapshot ready")
            completion(Entry(data:result))
        }
    }
}

private struct Face: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var body: some View {
        Group {
            if family == .systemLarge {
                Dashboard(data:entry.data,preview:entry.preview)
            } else {
                Card(summary:entry.data.summary,preview:entry.preview,direct:entry.data.direct,small:family == .systemSmall)
            }
        }
        .containerBackground(for:.widget) { Ink.sky }
        .widgetURL(URL(string:"clashpulse-local://connections"))
    }
}

struct PulseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:Summary.kind,provider:Provider()) { Face(entry:$0) }
            .configurationDisplayName("Clash Pulse")
            .description("查看活跃连接、上下行速度和进程分布。点击查看实时连接和节点。")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
            .contentMarginsDisabled()
            .containerBackgroundRemovable(false)
    }
}
@main struct PulseBundle: WidgetBundle {
    var body: some Widget { PulseWidget() }
}
