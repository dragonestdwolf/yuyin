import AppIntents
import SwiftUI
import WidgetKit

struct ClipFace: View {
    let state: RecordingState
    let family: WidgetFamily
    let resources: Bundle
    @Environment(\.accessibilityReduceMotion) var reduced
    private var mode: RecordingMode? { state.effectiveMode }
    private var open: Bool { mode != nil }
    private let poses = ["01","06","09","12","15","18","21","25","31"]
    var body: some View {
        let small = family == .systemSmall
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                if small { HStack { status; Spacer(); charge }.font(.caption2.bold()) }
                GeometryReader { bounds in
                    ZStack {
                        if let closedPath = resources.path(forResource: "pose01", ofType: "png"),
                           let closedImg = UIImage(contentsOfFile: closedPath) {
                            Image(uiImage: closedImg).renderingMode(.original).resizable()
                                .scaledToFit()
                                .frame(width: bounds.size.width, height: bounds.size.height)
                                .opacity(open ? 0 : 1)
                                .animation(reduced ? nil : .easeInOut(duration: 0.25), value: open)
                        }
                        if let openPath = resources.path(forResource: "pose31", ofType: "png"),
                           let openImg = UIImage(contentsOfFile: openPath) {
                            Image(uiImage: openImg).renderingMode(.original).resizable()
                                .scaledToFit()
                                .frame(width: bounds.size.width, height: bounds.size.height)
                                .opacity(open ? 1 : 0)
                                .animation(reduced ? nil : .easeInOut(duration: 0.25), value: open)
                        }
                    }
                }.accessibilityHidden(true)
                if small { timer.font(.system(size: 19, weight: .medium, design: .rounded)) }
            }
            if !small {
                VStack(alignment: .leading, spacing: mode == nil ? 10 : 7) {
                    status.font(.subheadline.bold())
                    timer.font(.system(size: 30, weight: .medium, design: .rounded))
                    charge.font(.subheadline)
                    if let activeMode = mode {
                        yieldButton(for: activeMode)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.foregroundStyle(.white)
    }
    private var statusColor: Color {
        switch mode {
        case .locked: return .red
        case .yielded: return .orange
        case .recovering: return .yellow
        case nil: return .gray
        }
    }
    private var statusText: String {
        switch mode {
        case .locked: return "录音中"
        case .yielded: return "已暂让"
        case .recovering: return "等待恢复"
        case nil: return "未录音"
        }
    }
    private var status: some View {
        HStack(spacing: 4) {
            Circle().fill(statusColor).frame(width: 7, height: 7)
            Text(statusText).lineLimit(1)
        }
    }
    private var charge: some View {
        HStack(spacing: 4) {
            Image(systemName: "headphones")
            Text(state.level.map { "\($0)%" } ?? "—").monospacedDigit()
        }.foregroundStyle(state.level.map { $0 <= 20 ? Color.orange : .green } ?? .secondary)
    }
    @ViewBuilder private var timer: some View {
        if mode == .locked, let start = state.started {
            Text(timerInterval: start...Date.distantFuture, countsDown: false).monospacedDigit()
                .multilineTextAlignment(family == .systemSmall ? .center : .leading).minimumScaleFactor(0.6)
        } else {
            Text(String(format: "%02d:%02d", max(0, state.seconds) / 60, max(0, state.seconds) % 60)).monospacedDigit()
        }
    }
    private func yieldButton(for activeMode: RecordingMode) -> some View {
        let isLocked = activeMode == .locked
        let accent: Color = activeMode == .yielded ? .orange : .yellow
        return Button(intent: ToggleRecordingYieldIntent()) {
            HStack(spacing: 5) {
                Image(systemName: isLocked ? "pause.fill" : "mic.fill")
                    .font(.caption2.weight(.semibold))
                Text(isLocked ? "暂让媒体" : "收回录音")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(isLocked ? Color.white : accent)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isLocked ? Color.white.opacity(0.14) : accent.opacity(0.18))
            )
            .overlay(
                Capsule()
                    .stroke(isLocked ? Color.white.opacity(0.18) : accent.opacity(0.45), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}
