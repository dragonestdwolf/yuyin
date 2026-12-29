import SwiftUI
import AVFoundation

private struct TransferStatus: View {
    @ObservedObject var ear: ChunkStore
    @EnvironmentObject var store: ChunkStore
    @EnvironmentObject var link: ServerLink
    var body: some View {
        let ms = ear.pendingMs + store.pendingMs
        Section {
            if let error = ear.writeError ?? store.writeError {
                Label("保存失败：" + error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            NavigationLink { ServiceView() } label: {
                LabeledContent("同步到 Mac", value: link.summary.0)
            }
            if ms > 0 {
                LabeledContent("手机待传", value: "\((ms + 999) / 1000) 秒")
                if link.paired {
                    Button("重新同步") {
                        USBLink.shared.ensureRunning()
                        Task {
                            try? await Task.sleep(for: .milliseconds(300))
                            await link.probeAll()
                            store.kick()
                            ear.kick()
                        }
                    }
                }
            }
        }
    }
}

private struct History: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var ear: Headset
    @EnvironmentObject var link: ServerLink
    @State private var query = ""
    @State private var calendar = false
    @State private var lines = [Line]()
    @State private var error: String?
    @State private var busy = false
    private var matches: [Line] {
        query.isEmpty ? lines : lines.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    if app.demoDay { Label("演示记录", systemImage: "info.circle") }
                    else {
                        TransferStatus(ear: ear.store)
                    }
                }
                Section {
                    if let error { Text(error).foregroundStyle(.secondary) }
                    if matches.isEmpty {
                        if busy { ProgressView() }
                        else if !query.isEmpty { ContentUnavailableView.search(text: query) }
                        else {
                            ContentUnavailableView("还没有记录", systemImage: "waveform",
                                description: Text(link.paired ? "录音同步并转写后会出现在这里。" : "可以先录音，配对 Mac 后再同步转写。"))
                        }
                    }
                    ForEach(matches) { line in
                        NavigationLink { EntryDetail(line: line) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(line.text).lineLimit(3)
                                HStack {
                                    Text(Date(timeIntervalSince1970: Double(line.t)/1000), style: .time)
                                    if line.draft == true { Text("初稿") }
                                    if line.low == true || line.hide == true { Text("待核对") }
                                }.font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 3)
                        }
                    }
                } header: { Text(app.date.formatted(date: .long, time: .omitted)) }
            }
            .navigationTitle("记录")
            .searchable(text: $query, prompt: "搜索当天原话")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) { Button { calendar = true } label: { Label("选择日期", systemImage: "calendar") } }
            }
            .sheet(isPresented: $calendar) {
                NavigationStack {
                    DatePicker("日期", selection: $app.date, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical).padding().navigationTitle("选择日期").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("今天") { app.date = Date(); calendar = false } }
                            ToolbarItem(placement: .confirmationAction) { Button("完成") { calendar = false } }
                        }
                }.presentationDetents([.medium,.large])
            }
            .refreshable { await load() }
            .task(id: app.dateKey + String(app.demoDay) + String(link.paired)) {
                lines = []; error = nil
                repeat {
                    await load()
                    try? await Task.sleep(for: .seconds(12))
                } while !Task.isCancelled && Calendar.current.isDateInToday(app.date)
            }
        }
    }
    private func load() async {
        let date = app.date, demo = app.demoDay
        if demo { lines = (Demo.day(for: date)?.segments ?? []).flatMap(\.lines).sorted { $0.t > $1.t }; return }
        guard link.paired else { return }
        let key = "journal-" + app.dateKey
        if lines.isEmpty, let cached = Cache.load(key, as: [Line].self) { lines = cached.0 }
        busy = true
        defer { busy = false }
        let start = Calendar.current.startOfDay(for: date)
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return }
        var cursor: String?
        var result = [Line]()
        do {
            repeat {
                let page = try await Server.lines(from: Int(start.timeIntervalSince1970*1000), to: Int(end.timeIntervalSince1970*1000), after: cursor)
                try Task.checkCancellation()
                result += page.0; cursor = page.1
            } while cursor != nil
            guard app.date == date, !app.demoDay else { return }
            lines = result.sorted { $0.t > $1.t }; error = nil
            if let data = try? JSONEncoder().encode(lines) { Cache.save(key, data) }
        } catch {
            if !Task.isCancelled && app.date == date { self.error = "无法刷新，请检查 Mac 连接。已缓存的记录仍可查看。" }
        }
    }
}

private struct EntryDetail: View {
    let line: Line
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var ear: Headset
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var message: String?
    @State private var saved = false
    @State private var task: Task<Void, Never>?
    var body: some View {
        List {
            Section {
                Text(line.text).textSelection(.enabled).font(.body).lineSpacing(5)
                if line.low == true || line.hide == true { Label("识别结果待核对", systemImage: "exclamationmark.circle") }
            } header: { Text(Date(timeIntervalSince1970: Double(line.t)/1000).formatted()) }
            Section {
                Button { play() } label: {
                    Label(playing ? "停止回听" : "回听原声", systemImage: playing ? "stop.fill" : "play.fill")
                }.disabled(ear.active || app.demoDay)
                Button { Task { await save() } } label: {
                    Label(saved ? "已加入灵感" : "加入灵感", systemImage: saved ? "checkmark" : "lightbulb")
                }.disabled(saved || app.demoDay)
                ShareLink(item: line.text)
            } footer: {
                if ear.active { Text("请先停止耳机录音再回听。") }
                if let message { Text(message) }
            }
        }.navigationTitle("原话").navigationBarTitleDisplayMode(.inline)
        .onDisappear { stop() }
    }
    func stop() {
        task?.cancel(); player?.stop(); player = nil; playing = false
    }
    func play() {
        if playing { stop(); return }
        playing = true; message = nil
        task = Task {
            defer { playing = false }
            do {
                let data = try await Server.audio(lineID: line.id)
                guard !Task.isCancelled, !ear.active else { return }
                try AVAudioSession.sharedInstance().setCategory(.playback)
                let p = try AVAudioPlayer(data: data)
                player = p
                guard p.play() else { message = "无法播放"; return }
                try await Task.sleep(for: .seconds(p.duration))
            } catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }
    func save() async {
        struct Response: Decodable { let ok: Bool }
        do {
            let r = try await V5API.send("/v1/sparks", json: ["quote": line.text, "utt": line.id, "origin":"manual"], as: Response.self)
            saved = r.ok; message = saved ? "在灵感中收藏后可长期保留。" : "未保存"
        } catch { message = error.localizedDescription }
    }
}

private struct FeatureIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.title2).foregroundStyle(.white)
            .frame(width: 46, height: 46).background(.blue, in: Circle())
    }
}

struct Ideas: View {
    @EnvironmentObject var ear: Headset
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var link: ServerLink
    @StateObject private var model = SummaryModel()
    @State private var saved = false
    @State private var search = ""
    @State private var ask = false
    @State private var synthesis = false
    @State private var rescue = false
    @State private var insight: Insight?
    @State private var seed = ""
    private var entries: [SparkItem] {
        ((saved ? model.saved : model.recent)?.sparks ?? []).filter {
            search.isEmpty || ($0.title + $0.quote).localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if app.demoDay { Label("演示灵感", systemImage: "info.circle") }
                if let message = model.error { Text(message).foregroundStyle(.secondary) }
                if !saved, search.isEmpty, let items = model.insights?.insights, !items.isEmpty {
                    Section {
                        HStack(spacing: 14) {
                            FeatureIcon(symbol: "sparkles")
                            Text("灵感总结").font(.headline)
                        }.padding(.vertical, 6).listRowSeparator(.hidden)
                        ForEach(items) { item in
                            Button { insight = item } label: {
                                HStack { Text(item.title).foregroundStyle(.primary); Spacer(); Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary) }
                            }.buttonStyle(.plain).padding(.vertical, 5)
                        }
                    }
                }
                Section {
                    Picker("范围", selection: $saved) {
                        Text("最近").tag(false)
                        Text("已收藏").tag(true)
                    }.pickerStyle(.segmented)
                    if entries.isEmpty {
                        ContentUnavailableView {
                            FeatureIcon(symbol: "lightbulb")
                            Text(search.isEmpty ? (saved ? "还没有收藏" : "还没有灵感") : "没有匹配的灵感")
                        } description: {
                            Text(search.isEmpty ? (saved ? "在灵感上左滑即可收藏。" : "在记录中打开一句原话，选择“加入灵感”。") : "试试其他关键词。")
                        }
                    }
                    ForEach(entries) { sp in
                        NavigationLink {
                            IdeaDetail(item: sp, model: model)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(sp.title).font(.headline)
                                if sp.quote != sp.title { Text(sp.quote).lineLimit(2).foregroundStyle(.secondary) }
                                if sp.saved { Label("已收藏", systemImage: "star.fill").font(.caption).foregroundStyle(.orange) }
                            }
                        }.swipeActions {
                            Button(sp.saved ? "取消收藏" : "收藏") { Task { await model.star(sp) } }.tint(.orange)
                        }
                    }
                } footer: { if !saved { Text("最近的灵感保留 48 小时，收藏后长期保留。") } }
            }
            .scrollContentBackground(.hidden).background(Color.black)
            .navigationTitle("灵感")
            .searchable(text: $search, prompt: "搜索灵感")
            .toolbar {
                Menu {
                    Button("提问", systemImage: "text.bubble") { seed = ""; ask = true }
                    Button("汇总收藏", systemImage: "doc.text") { synthesis = true }
                    Button("查看已过滤的灵感", systemImage: "line.3.horizontal.decrease.circle") { rescue = true }
                } label: { Image(systemName: "ellipsis").font(.title3).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(.white.opacity(0.11), in: Circle()).accessibilityLabel("更多操作") }
                .disabled(!link.paired && !app.demoDay)
            }
            .task(id: String(app.demoDay) + String(link.paired)) {
                model.insights = nil; model.saved = nil; model.recent = nil; model.error = nil
                if link.paired || app.demoDay { await model.load() }
            }
            .refreshable { await model.load() }
            .sheet(isPresented: $ask) { AskAISheet(seed: seed) { Task { await model.load() } } }
            .sheet(isPresented: $synthesis) { SynthSheet() }
            .sheet(isPresented: $rescue) { RescueSheet { Task { await model.load() } } }
            .sheet(item: $insight) { item in
                NavigationStack {
                    List {
                        Section {
                            Text(item.title).font(.headline)
                            if let sub = item.sub { Text(sub) }
                            if let tip = item.tip { Text(tip) }
                        }
                        Section("依据") { ForEach(item.evidence, id: \.self) { Text($0) } }
                        Button("继续提问") { seed = item.title; insight = nil; ask = true }
                        if item.can_done == true {
                            Button("标记完成") {
                                Task {
                                    struct Reply: Decodable { let ok: Bool }
                                    do {
                                        _ = try await V5API.send("/v1/insights/\(item.id)/done", json: [:], as: Reply.self)
                                        await model.load()
                                    } catch { model.error = error.localizedDescription }
                                    insight = nil
                                }
                            }
                        }
                    }.navigationTitle("总结").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { insight = nil } }
                }
            }
        }
    }
}

private struct IdeaDetail: View {
    let item: SparkItem
    @ObservedObject var model: SummaryModel
    @EnvironmentObject var ear: Headset
    @Environment(\.dismiss) var dismiss
    @StateObject private var player = ClipPlayer()
    var body: some View {
        List {
            Section {
                Text(item.title).font(.headline)
                Text(item.quote).textSelection(.enabled)
                if let when = item.when { Text(when).foregroundStyle(.secondary) }
            }
            Button(item.saved ? "取消收藏" : "收藏", systemImage: item.saved ? "star.slash" : "star") {
                Task { await model.star(item); dismiss() }
            }
            if let a = item.t_ms, let d = item.dur_ms {
                Button(player.playing == nil ? "回听原声" : "停止回听", systemImage: player.playing == nil ? "play" : "stop") {
                    player.toggle(id: item.id, a: a, b: a+d)
                }.disabled(ear.active || DemoV5.on)
            }
            ShareLink(item: item.quote)
        }.navigationTitle("灵感详情").navigationBarTitleDisplayMode(.inline)
        .onDisappear { player.stopPlayback() }
    }
}

struct Preferences: View {
    @EnvironmentObject var ear: Headset
    @EnvironmentObject var link: ServerLink
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var pendant: Pendant
    @AppStorage("usePendant") private var usesPendant = false
    @State private var pairing = false
    @State private var diagnostics = false
    @StateObject private var obs = ObsModel()
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        FeatureIcon(symbol: usesPendant ? "dot.radiowaves.left.and.right" : "headphones")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(usesPendant ? pendant.name : (Config.demo ? "FreeClip 2" : ear.name)).font(.headline)
                            Text(usesPendant ? "余音吊坠" : "FreeClip 2 · " + ear.status).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 8)
                    if usesPendant {
                        Button("管理吊坠") { pairing = true }
                    } else {
                        Button("重新选择耳机") { ear.forget(); app.tab = 0 }.disabled(ear.active || app.demoDay)
                    }
                }
                Section("同步与存储") {
                    NavigationLink { ServiceView() } label: { LabeledContent { Text(link.summary.0) } label: { Label("Mac", systemImage: "desktopcomputer") } }
                    Toggle(isOn: $link.cellularOK) { Label("允许使用蜂窝数据", systemImage: "antenna.radiowaves.left.and.right") }
                    NavigationLink { KeepView() } label: { Label("原始录音保留时间", systemImage: "archivebox") }
                }
                Section("识别与整理") {
                    NavigationLink { EngineView() } label: { Label("转写引擎", systemImage: "waveform") }
                    NavigationLink("我的声音") { VoiceView() }
                    NavigationLink { FocusRulesView() } label: { Label("总结与专注规则", systemImage: "sparkles") }
                }
                Section {
                    NavigationLink { PushView() } label: { Label("通知", systemImage: "bell") }
                    NavigationLink { SourcesView() } label: { Label("其他数据来源", systemImage: "square.stack") }
                    NavigationLink { LanguageView() } label: { Label("语言", systemImage: "globe") }
                    Button("服务诊断") { diagnostics = true }
                    Toggle("浏览演示数据", isOn: $app.demoDay)
                        .disabled(ear.active || (usesPendant && pendant.link == .connected && !pendant.paused))
                    LabeledContent("版本", value: AboutView.version)
                }
            }
            .scrollContentBackground(.hidden).background(Color.black)
            .navigationTitle("设置")
            .task { if link.paired { await link.refreshConfig() } }
            .sheet(isPresented: $pairing) { LinkSheet() }
            .sheet(isPresented: $diagnostics) { ObservabilitySheet(m: obs).task { await obs.load() } }
        }
    }
}

private struct PendingAudio: View {
    @ObservedObject var chunks: ChunkStore
    var body: some View {
        if let error = chunks.writeError {
            Text("保存失败：" + error).foregroundStyle(.red)
        } else if chunks.pendingMs > 0 {
            Text(String(format: "%.1f 秒待同步", Double(chunks.pendingMs) / 1000))
        } else {
            Text("查看录音与转写")
        }
    }
}

struct Journal: View {
    let previewOpen: Bool
    @EnvironmentObject var ear: Headset
    @EnvironmentObject var pendant: Pendant
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var store: ChunkStore
    @AppStorage("usePendant") var usesPendant = false
    @State private var pairing = false
    @State private var history = false
    private var opened: Bool { ear.recording || (Config.demo && previewOpen) }
    private var action: String { ear.recording ? "停止录音" : ear.active ? "取消" : "开始录音" }
    private var header: some View {
        HStack {
            Text(usesPendant ? "余音吊坠" : (Config.demo || ear.name == "选择蓝牙耳机") ? "FreeClip 2" : ear.name)
                .font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
            Spacer()
            Menu {
                Picker("音频来源", selection: Binding(get: { usesPendant }, set: { choice in
                    guard choice != usesPendant else { return }
                    usesPendant = choice
                    if choice { pendant.setPaused(true); pendant.connect() }
                    else { pendant.disconnect() }
                })) {
                    Text("FreeClip 2").tag(false)
                    Text("余音吊坠").tag(true)
                }
                if !usesPendant { Button("重新选择耳机") { ear.forget() } }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath").font(.title3)
                    .frame(width: 46, height: 46).background(.white.opacity(0.11), in: Circle())
            }.disabled(ear.active || app.demoDay || (pendant.link == .connected && !pendant.paused))
                .accessibilityLabel("音频来源")
        }
    }
    private var headsetControl: some View {
        VStack(spacing: 12) {
            Button {
                guard !app.demoDay else { return }
                if ear.active { ear.manualStop() } else { ear.start() }
            } label: {
                VStack(spacing: 12) {
                    CaseMotion(open: opened)
                        .aspectRatio(8.0 / 9, contentMode: .fit)
                        .frame(maxWidth: 310).accessibilityHidden(true)
                    HStack(spacing: 9) {
                        if opened { Circle().fill(.red).frame(width: 9, height: 9) }
                        Text(app.demoDay ? (opened ? "开盖演示" : "合盖演示") : ear.status)
                        if ear.recording {
                            Text(String(format: "%02d:%02d", ear.seconds / 60, ear.seconds % 60)).monospacedDigit()
                        }
                    }.font(.headline)
                    if !app.demoDay { Text("轻点耳机盒" + action).font(.subheadline).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(action).accessibilityValue(ear.status)
            if ear.name != "选择蓝牙耳机" {
                BatteryBadge(name: ear.name, recording: ear.recording)
            }
            ForEach(ear.choices, id: \.uid) { port in
                Button("选择 " + port.portName + " 并开始") { ear.select(port) }
                    .buttonStyle(.borderedProminent).tint(.blue)
            }
        }
    }
    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing: 20) {
                    header
                    Spacer(minLength: 0)
                    if usesPendant {
                        Button { pairing = true } label: {
                            Label(pendant.link == .connected ? pendant.name : "连接吊坠", systemImage: "dot.radiowaves.left.and.right")
                        }.disabled(app.demoDay)
                        if pendant.link == .connected {
                            Button(pendant.paused ? "开始录音" : "暂停录音") { pendant.setPaused(!pendant.paused) }
                                .buttonStyle(.bordered).disabled(app.demoDay)
                        }
                    } else { headsetControl }
                    Spacer(minLength: 0)
                    Button { history = true } label: {
                        HStack(spacing: 14) {
                            FeatureIcon(symbol: "waveform")
                            VStack(alignment: .leading, spacing: 4) {
                                Text("全部记录").font(.headline)
                                PendingAudio(chunks: usesPendant ? store : ear.store).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(18).background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24))
                    }.buttonStyle(.plain)
                }.padding(20).frame(minHeight: g.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.black.ignoresSafeArea()).tint(.white)
        .sheet(isPresented: $history) { History().tint(.blue) }
        .sheet(isPresented: $pairing) { LinkSheet().tint(.blue) }
    }
}
