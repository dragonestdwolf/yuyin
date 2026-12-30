import ActivityKit
import AppIntents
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
        let mode = state.effectiveMode
        let staleTimeout: TimeInterval = (mode == .yielded || mode == .recovering) ? 1800 : 180
        if now.timeIntervalSince(state.heartbeat) > staleTimeout {
            state.started = nil
            state.mode = nil
        }
        if now.timeIntervalSince(state.measured ?? .distantPast) > 1800 { state.level = nil }
        var entries = [Snapshot(date: now, state: state)]
        if state.level != nil, let measured = state.measured {
            var expired = state
            expired.level = nil
            entries.append(Snapshot(date: measured.addingTimeInterval(1800), state: expired))
        }
        let refresh: TimeInterval = state.effectiveMode == .locked ? 120 : 900
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(refresh))))
    }
}

private struct WidgetFace: View {
    @Environment(\.widgetFamily) var family
    let state: RecordingState
    var body: some View {
        ClipFace(state: state, family: family, resources: .main)
            .containerBackground(.black, for: .widget)
            .widgetURL(URL(string: state.effectiveMode == .yielded ? "yuyin://resume" : "yuyin://open"))
    }
}

@main struct ClipWidgetBundle: WidgetBundle {
    var body: some Widget {
        ClipWidget()
        RecordingLiveActivity()
    }
}

struct ClipWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: RecordingState.kind, provider: Provider()) { entry in
            WidgetFace(state: entry.state)
        }
        .configurationDisplayName("耳机录音")
        .description("查看录音状态、时长和耳机电量。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingAttributes.self) { context in
            LockScreenActivityView(state: context.state)
                .activityBackgroundTint(.black.opacity(0.86))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(activityURL(for: context.state.mode))
        } dynamicIsland: { context in
            let state = context.state
            let accent = modeColor(state.mode)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: statusIcon(for: state))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(accent)
                        Text(modeTitle(state.mode))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "headphones")
                            .font(.caption2)
                        Text(state.battery.map { "\($0)%" } ?? "—")
                            .monospacedDigit()
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(batteryColor(state.battery))
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            LiveActivityTimer(state: state)
                                .font(.system(size: 22, weight: .medium, design: .rounded))
                                .foregroundStyle(state.mode == .locked ? Color.white : Color.white.opacity(0.75))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Text(expandedSubtitle(for: state))
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        YieldToggleCapsule(mode: state.mode)
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: compactLeadingIcon(for: state.mode))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
            } compactTrailing: {
                switch state.mode {
                case .locked:
                    LiveActivityTimer(state: state)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 48, alignment: .trailing)
                case .yielded:
                    Text("暂让")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                case .recovering:
                    Text("重连")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.yellow)
                }
            } minimal: {
                Image(systemName: minimalIcon(for: state.mode))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
            }
            .widgetURL(activityURL(for: state.mode))
            .keylineTint(accent)
        }
    }
}

private struct LockScreenActivityView: View {
    let state: RecordingAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(modeColor(state.mode))
                        .frame(width: 7, height: 7)
                    Text(modeTitle(state.mode))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                HStack(spacing: 4) {
                    Image(systemName: state.mode == .yielded ? "headphones" : statusIcon(for: state))
                        .font(.caption2)
                    Text(lockScreenMeta(for: state))
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            LiveActivityTimer(state: state)
                .font(.system(size: 24, weight: .medium, design: .rounded))
                .foregroundStyle(state.mode == .locked ? Color.white : Color.white.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Spacer(minLength: 4)

            YieldToggleCapsule(mode: state.mode)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

private struct LiveActivityTimer: View {
    let state: RecordingAttributes.ContentState

    var body: some View {
        if state.mode == .locked, let anchor = state.timerAnchor {
            Text(timerInterval: anchor...Date.distantFuture, countsDown: false)
                .monospacedDigit()
        } else {
            Text(formatMMSS(state.elapsedSeconds))
                .monospacedDigit()
        }
    }
}

private struct YieldToggleCapsule: View {
    let mode: RecordingMode

    var body: some View {
        let isLocked = mode == .locked
        let accent = modeColor(mode)
        Button(intent: ToggleRecordingYieldIntent()) {
            HStack(spacing: 4) {
                Image(systemName: isLocked ? "pause.fill" : "mic.fill")
                    .font(.caption2.weight(.semibold))
                Text(isLocked ? "暂让" : "收回")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(isLocked ? Color.white : accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(isLocked ? Color.white.opacity(0.14) : accent.opacity(0.2))
            )
            .overlay(
                Capsule()
                    .stroke(isLocked ? Color.white.opacity(0.18) : accent.opacity(0.45), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}

private func modeColor(_ mode: RecordingMode) -> Color {
    switch mode {
    case .locked: return .red
    case .yielded: return .orange
    case .recovering: return .yellow
    }
}

private func modeTitle(_ mode: RecordingMode) -> String {
    switch mode {
    case .locked: return "录音中"
    case .yielded: return "已暂让媒体"
    case .recovering: return "等待恢复"
    }
}

private func statusIcon(for state: RecordingAttributes.ContentState) -> String {
    switch state.mode {
    case .locked: return state.locked ? "lock.fill" : "mic.fill"
    case .yielded: return "pause.fill"
    case .recovering: return "arrow.clockwise"
    }
}

private func compactLeadingIcon(for mode: RecordingMode) -> String {
    switch mode {
    case .locked: return "lock.fill"
    case .yielded: return "pause.fill"
    case .recovering: return "waveform"
    }
}

private func minimalIcon(for mode: RecordingMode) -> String {
    switch mode {
    case .locked: return "mic.fill"
    case .yielded: return "pause.fill"
    case .recovering: return "arrow.clockwise"
    }
}

private func batteryColor(_ battery: Int?) -> Color {
    guard let battery else { return .secondary }
    return battery <= 20 ? .orange : .white.opacity(0.75)
}

private func lockScreenMeta(for state: RecordingAttributes.ContentState) -> String {
    var parts: [String] = []
    if !state.headsetName.isEmpty { parts.append(state.headsetName) }
    if let battery = state.battery { parts.append("\(battery)%") }
    return parts.isEmpty ? (state.subtitle ?? "耳机") : parts.joined(separator: " · ")
}

private func expandedSubtitle(for state: RecordingAttributes.ContentState) -> String {
    if let subtitle = state.subtitle, !subtitle.isEmpty { return subtitle }
    return state.headsetName.isEmpty ? "耳机录音" : state.headsetName
}

private func formatMMSS(_ seconds: Int) -> String {
    let s = max(0, seconds)
    return String(format: "%02d:%02d", s / 60, s % 60)
}

private func activityURL(for mode: RecordingMode) -> URL? {
    URL(string: mode == .yielded ? "yuyin://resume" : "yuyin://open")
}
