import SwiftUI
import WidgetKit

struct ClipFace: View {
    let state: RecordingState
    let family: WidgetFamily
    let resources: Bundle
    @Environment(\.accessibilityReduceMotion) var reduced
    private var open: Bool { state.started != nil }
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
                VStack(alignment: .leading, spacing: 10) {
                    status.font(.subheadline.bold())
                    timer.font(.system(size: 30, weight: .medium, design: .rounded))
                    charge.font(.subheadline)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.foregroundStyle(.white)
    }
    private var status: some View {
        HStack(spacing: 4) {
            Circle().fill(open ? Color.red : .gray).frame(width: 7, height: 7)
            Text(open ? "录音中" : "未录音")
        }
    }
    private var charge: some View {
        HStack(spacing: 4) {
            Image(systemName: "headphones")
            Text(state.level.map { "\($0)%" } ?? "—").monospacedDigit()
        }.foregroundStyle(state.level.map { $0 <= 20 ? Color.orange : .green } ?? .secondary)
    }
    @ViewBuilder private var timer: some View {
        if let start = state.started {
            Text(timerInterval: start...Date.distantFuture, countsDown: false).monospacedDigit()
                .multilineTextAlignment(family == .systemSmall ? .center : .leading).minimumScaleFactor(0.6)
        } else {
            Text(String(format: "%02d:%02d", state.seconds / 60, state.seconds % 60)).monospacedDigit()
        }
    }
}
