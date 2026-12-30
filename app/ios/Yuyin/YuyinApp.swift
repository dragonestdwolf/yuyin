import SwiftUI
import WidgetKit

@main
struct YuyinApp: App {
    @StateObject private var app = AppModel()
    @ObservedObject private var headset = Headset.shared
    init() {
        MainActor.assumeIsolated {
            RecordingIntentBridge.toggleYield = { Headset.shared.toggleYield() }
        }
        USBLink.shared.start()
        SnapTool.runIfAsked()
        if let v = Config.argText("-setlang"), AppLanguage.options.contains(v) { AppLanguage.set(v) }     // 测试用：-setlang system | zh-Hans | en，和在设置里点是一回事（下次打开生效）
        if ProcessInfo.processInfo.arguments.contains("-langclose") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { AppLanguage.closeToApply() } }   // 测试用：2 秒后走一遍「现在关掉」
    }
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app).environmentObject(app.pendant).environmentObject(app.store).environmentObject(app.context).environmentObject(app.dog)
                .environmentObject(ServerLink.shared)
                .environmentObject(headset)
                .tint(.blue)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var headset: Headset
    @Environment(\.scenePhase) private var phase
    private var link: ServerLink { ServerLink.shared }      // 不订阅：它每次试地址都会变，订阅了整个 App 都跟着重画
    @State private var previewOpen = false
    @State private var notice: String?
    var body: some View {
        TabView(selection: $app.tab) {
            Journal(previewOpen: previewOpen).tabItem { Label("录音", systemImage: "waveform") }.tag(0)
            RecordView().tabItem { Label("今日", systemImage: "list.bullet.rectangle") }.tag(1)
            ReviewView().tabItem { Label("回顾", systemImage: "calendar") }.tag(2)
            Preferences().tabItem { Label("设置", systemImage: "gearshape") }.tag(3)
        }
        .toolbarBackground(.visible, for: .tabBar)
        .onChange(of: phase) {
            if phase == .active {
                USBLink.shared.ensureRunning()
                headset.store.kick()
                app.store.kick()
            }
        }
        .onAppear {
            link.onChange = { [store = app.store, ear = headset.store, context = app.context] in store.kick(); ear.kick(); context.flush() }
            link.start()
            let args = ProcessInfo.processInfo.arguments           // 调试用：-pair <配对链接>，和点链接是一回事
            if args.contains("-check-battery") {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(15))
                    let snapshot = RecordingState.read()
                    if let folder = Bundle.main.builtInPlugInsURL, let bundle = Bundle(url: folder.appending(path: "ClipWidget.appex")) {
                        let face = ClipFace(state: snapshot, family: .systemSmall, resources: bundle)
                            .padding(16).frame(width: 170, height: 170).background(Color.black)
                        let renderer = ImageRenderer(content: face)
                        renderer.scale = 3
                        try? renderer.uiImage?.pngData()?.write(to: SnapTool.docs.appending(path: "battery-widget59.png"))
                    }
                    if app.tab == 1, let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene, let window = scene.keyWindow {
                        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                        }
                        try? image.pngData()?.write(to: SnapTool.docs.appending(path: "battery-home59.png"))
                    }
                }
            }
            if Config.demo && args.contains("-check-native") {
                Task { @MainActor in
                    if let folder = Bundle.main.builtInPlugInsURL,
                       let bundle = Bundle(url: folder.appending(path: "ClipWidget.appex")) {
                        for small in [true, false] {
                            for open in [true, false] {
                                let state = RecordingState(started: open ? Date().addingTimeInterval(-12) : nil)
                                let view = ClipFace(state: state, family: small ? .systemSmall : .systemMedium, resources: bundle)
                                    .padding(16).frame(width: small ? 170 : 364, height: 170).background(Color.black)
                                let renderer = ImageRenderer(content: view)
                                renderer.scale = 3
                                try? renderer.uiImage?.pngData()?.write(to: SnapTool.docs.appending(path: "widget-\(small)-\(open).png"))
                            }
                        }
                    }
                    for tab in [0, 4, 1, 2, 3] {
                        previewOpen = tab == 4
                        app.tab = previewOpen ? 0 : tab
                        try? await Task.sleep(for: .seconds(1.4))
                        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                              let window = scene.keyWindow else { continue }
                        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                        }
                        try? image.pngData()?.write(to: SnapTool.docs.appending(path: "native-\(tab).png"))
                    }
                    previewOpen = false
                    app.tab = 0
                }
            }
            if args.contains("-tour") { Task { for t in [1, 2, 3, 1] { try? await Task.sleep(nanoseconds: 3_400_000_000); withAnimation { app.tab = t } } } }   // 录演示用：每 3.4 秒换一栏，最后回到第一栏
            if Config.demo && args.contains("-record-tour") {
                Task { @MainActor in
                    let dir = SnapTool.docs.appending(path: "tour")
                    try? FileManager.default.removeItem(at: dir)
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    app.tab = 0; previewOpen = false
                    try? await Task.sleep(for: .milliseconds(700))
                    var recording = true
                    let capture = Task { @MainActor in
                        var idx = 0
                        while recording && idx < 220 {
                            if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                               let win = scene.keyWindow {
                                let fmt = UIGraphicsImageRendererFormat()
                                fmt.scale = 1.5
                                let img = UIGraphicsImageRenderer(bounds: win.bounds, format: fmt).image { _ in
                                    win.drawHierarchy(in: win.bounds, afterScreenUpdates: false)
                                }
                                if let jpg = img.jpegData(compressionQuality: 0.86) {
                                    try? jpg.write(to: dir.appending(path: String(format: "f_%04d.jpg", idx)))
                                    idx += 1
                                }
                            }
                            try? await Task.sleep(for: .milliseconds(80))
                        }
                    }
                    try? await Task.sleep(for: .milliseconds(900))
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) { previewOpen = true }
                    try? await Task.sleep(for: .milliseconds(1900))
                    NotificationCenter.default.post(name: .tourCommand, object: "openPipeline")
                    try? await Task.sleep(for: .milliseconds(2200))
                    NotificationCenter.default.post(name: .tourCommand, object: "closePipeline")
                    try? await Task.sleep(for: .milliseconds(650))
                    withAnimation { app.tab = 1 }
                    try? await Task.sleep(for: .milliseconds(1900))
                    withAnimation { app.tab = 2 }
                    try? await Task.sleep(for: .milliseconds(1500))
                    NotificationCenter.default.post(name: .tourCommand, object: "reviewWeek")
                    try? await Task.sleep(for: .milliseconds(1600))
                    NotificationCenter.default.post(name: .tourCommand, object: "reviewMonth")
                    try? await Task.sleep(for: .milliseconds(1500))
                    NotificationCenter.default.post(name: .tourCommand, object: "reviewFilter")
                    try? await Task.sleep(for: .milliseconds(1500))
                    withAnimation { app.tab = 0; previewOpen = false }
                    try? await Task.sleep(for: .milliseconds(900))
                    recording = false
                    await capture.value
                    try? Data("ok".utf8).write(to: dir.appending(path: "done.txt"))
                }
            }
            if let i = args.firstIndex(of: "-pair"), i + 1 < args.count { Task { notice = await link.pair(link: args[i + 1]); app.tab = 3 } }
        }
        .onOpenURL { url in                                   // yuyin://resume | yuyin://yield | yuyin://pair?u=…&c=…
            guard url.scheme == "yuyin" else { return }
            switch url.host {
            case "resume":
                Headset.shared.reclaimFromMedia()
            case "yield":
                Headset.shared.yieldForMedia()
            case "pair":
                Task { notice = await link.pair(link: url.absoluteString); app.tab = 3 }
            default:
                break
            }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("好") {} }
    }
}

extension Notification.Name {
    static let tourCommand = Notification.Name("yuyin.tourCommand")
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.line.opacity(0.6), lineWidth: 0.8))
            .shadow(color: Color(red: 0.06, green: 0.1, blue: 0.2).opacity(0.08), radius: 8, y: 2)
    }
}
