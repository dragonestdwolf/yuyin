import SwiftUI
import WidgetKit

struct Snapshot: TimelineEntry {
    let date: Date
    let state: RecordingState
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Snapshot { Snapshot(date: Date(), state: .init()) }
    func getSnapshot(in context: Context, completion: @escaping (Snapshot) -> Void) {
        completion(Snapshot(date: Date(), state: .read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Snapshot>) -> Void) {
        var state = RecordingState.read()
        let now = Date()
        if now.timeIntervalSince(state.heartbeat) > 180 { state.started = nil }
        if now.timeIntervalSince(state.measured ?? .distantPast) > 1800 { state.level = nil }
        var entries = [Snapshot(date: now, state: state)]
        if state.level != nil, let measured = state.measured {
            state.level = nil
            entries.append(Snapshot(date: measured.addingTimeInterval(1800), state: state))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(state.started == nil ? 900 : 120))))
    }
}

private struct WidgetFace: View {
    @Environment(\.widgetFamily) var family
    let state: RecordingState
    var body: some View {
        ClipFace(state: state, family: family, resources: .main)
            .containerBackground(.black, for: .widget)
    }
}
@main struct ClipWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: RecordingState.kind, provider: Provider()) { entry in WidgetFace(state: entry.state) }
            .configurationDisplayName("耳机录音").description("查看录音状态、时长和耳机电量。")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
