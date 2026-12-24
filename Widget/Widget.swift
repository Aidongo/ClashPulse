import SwiftUI
import WidgetKit


private struct Entry: TimelineEntry {
    let date = Date()
    let data: Activity
    var preview = false
    var placeholder = false
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(data:.unavailable,placeholder:true) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview { completion(Entry(data:.demo,preview:true)); return }
        sample(completion)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        sample { entry in
            completion(Timeline(entries:[entry],policy:.after(Date().addingTimeInterval(900))))
        }
    }
    private func sample(_ completion:@escaping (Entry)->Void) {
        DispatchQueue.global(qos:.utility).async {
            guard let (sample,day) = try? LedgerStore.local.refresh(fetch:{ try? Sample.fetch() },shared:.host) else {
                completion(Entry(data:.unavailable))
                return
            }
            let watches = WatchFile.local.load()
            let enriched = sample.map { raw in
                watches.contains(where:{$0.id.host == nil}) ? IdentityResolver().enrich(raw) : raw
            }
            completion(Entry(data:Activity.snapshot(enriched,day:day,watches:watches)))
        }
    }
}

private struct Face: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.widgetRenderingMode) var mode
    let entry: Entry
    var body: some View {
        Card(data:entry.data,family:family == .systemLarge ? .large : family == .systemMedium ? .medium : .small,
             mono:mode != .fullColor,preview:entry.preview,placeholder:entry.placeholder)
        .containerBackground(for:.widget) { Color(hex:0x0F1013) }
        .widgetURL(Destination.dashboard.url)
    }
}

struct PulseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:widgetKind,provider:Provider()) { Face(entry:$0) }
            .configurationDisplayName("Clash Pulse")
            .description("查看当日流量、活动地区及关注项的出口。点击打开看板。")
            .supportedFamilies([.systemSmall,.systemMedium,.systemLarge])
            .contentMarginsDisabled()
            .containerBackgroundRemovable(false)
    }
}
@main struct PulseBundle: WidgetBundle {
    var body: some Widget { PulseWidget() }
}
