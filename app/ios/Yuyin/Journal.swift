import SwiftUI
import AVFoundation

private struct TransferStatus: View {
    @ObservedObject var ear: ChunkStore
    @EnvironmentObject var store: ChunkStore
    @EnvironmentObject var link: ServerLink
    let queuedChunks: Int
    let syncedLines: Int
    let draftLines: Int
    var body: some View {
        let ms = ear.pendingMs + store.pendingMs
        let pendingPacks = (ms + 9_999) / 10_000
        Section {
            if let error = ear.writeError ?? store.writeError {
                Label("保存失败：" + error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            NavigationLink { ServiceView() } label: {
                LabeledContent("同步到 Mac", value: link.summary.0)
            }
            LabeledContent("手机待传") {
                if ms > 0 {
                    Text("\(dur(ms))（\(pendingPacks) 包）").foregroundStyle(.orange)
                } else {
                    Text("已全部同步").foregroundStyle(.green)
                }
            }
            LabeledContent("Mac 转写") {
                if queuedChunks > 0 {
                    Text("排队转写中 · 约 \(queuedChunks * 10) 秒").foregroundStyle(.orange)
                } else if draftLines > 0 {
                    Text("已转 \(syncedLines) 句 · \(draftLines) 句定稿中").foregroundStyle(.secondary)
                } else {
                    Text("已转 \(syncedLines) 句").foregroundStyle(.secondary)
                }
            }
            if ms > 0 && link.paired {
                Button(ear.uploading || store.uploading ? "正在同步…" : "立即同步") {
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

private func pinHighlighted(_ raw: String, size: CGFloat = 14) -> Text {
    let parts = raw.components(separatedBy: "**")
    return parts.enumerated().reduce(Text("")) { acc, item in
        let isKey = item.offset % 2 == 1 && !item.element.isEmpty
        return acc + (isKey
            ? Text(item.element).font(.system(size: size, weight: .semibold)).foregroundColor(.accentColor)
            : Text(item.element).font(.system(size: size)).foregroundColor(.primary.opacity(0.88)))
    }
}

struct History: View {
    var initialMode: Int = 0
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var ear: Headset
    @EnvironmentObject var link: ServerLink
    @State private var mode = 0         // 0: 已整理要点（可直接 Pin 灵感）, 1: 全部原话
    @State private var query = ""
    @State private var calendar = false
    @State private var lines = [Line]()
    @State private var queued = 0
    @State private var pinned = Set<String>()
    @State private var error: String?
    @State private var busy = false
    private var matches: [Line] {
        query.isEmpty ? lines : lines.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }
    private var cookedScenes: [DayScene] {
        guard app.demoDay || app.day?.date == app.dateKey else { return [] }
        return app.scenes.filter { !$0.missing && $0.summ != nil }.sorted { $0.a > $1.a }
    }
    private var draftCount: Int { lines.filter { $0.draft == true }.count }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    if app.demoDay { Label("演示记录", systemImage: "info.circle") }
                    else {
                        TransferStatus(ear: ear.store, queuedChunks: queued, syncedLines: lines.count, draftLines: draftCount)
                    }
                    Section {
                        Picker("视图", selection: $mode) {
                            Text("已整理 · 可摘灵感").tag(0)
                            Text("全部原话（\(lines.count)）").tag(1)
                        }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                }
                if mode == 0 && query.isEmpty {
                    if cookedScenes.isEmpty {
                        Section {
                            ContentUnavailableView("暂无已整理段落", systemImage: "sparkles",
                                description: Text(lines.isEmpty ? "录音同步并转写后会自动整理到这里。" : "正在后台提炼要点，可先切到「全部原话」查看。"))
                        }
                    } else {
                        ForEach(cookedScenes) { sc in
                            if let sm = sc.summ {
                                let segKey = "\(sc.a)"
                                let isPinned = pinned.contains(segKey)
                                Section {
                                    NavigationLink { EpisodeView(date: app.dateKey, a: sc.a) } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 6) {
                                                Text(sm.title.isEmpty ? sc.doing : sm.title).font(.headline)
                                                Spacer(minLength: 4)
                                                if let tp = sm.topic, !tp.isEmpty, tp != "日常", tp != "其他" {
                                                    Text("#\(tp)").font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                                        .background(.blue, in: Capsule())
                                                }
                                            }
                                            if let tags = sm.tags, !tags.isEmpty {
                                                HStack(spacing: 5) {
                                                    ForEach(tags.prefix(3), id: \.self) { t in
                                                        Text(t).font(.caption2.weight(.medium)).foregroundStyle(.blue)
                                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                                            .background(.blue.opacity(0.14), in: Capsule())
                                                    }
                                                }
                                            }
                                            pinHighlighted(sm.gist, size: 13.5).lineLimit(2)
                                        }.padding(.vertical, 2)
                                    }
                                    ForEach(Array((sm.points ?? []).enumerated()), id: \.offset) { _, pt in
                                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                                            Circle().fill(.blue.opacity(0.75)).frame(width: 4, height: 4)
                                            pinHighlighted(pt, size: 13.5).lineSpacing(2)
                                        }
                                    }
                                    Button {
                                        Task { await pinSegment(sm, at: sc.a) }
                                    } label: {
                                        Label(isPinned ? "已整段摘进灵感库" : "整段摘进灵感库", systemImage: isPinned ? "pin.fill" : "pin")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(isPinned ? .orange : .blue)
                                    }.disabled(isPinned || app.demoDay)
                                } header: {
                                    Text("\(Date(timeIntervalSince1970: Double(sc.a)/1000), style: .time) – \(Date(timeIntervalSince1970: Double(sc.b)/1000), style: .time) · \(sc.whoLine)")
                                }
                            }
                        }
                    }
                } else {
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
                                        if line.draft == true { Text("初稿").foregroundStyle(.orange) }
                                        if line.low == true || line.hide == true { Text("待核对") }
                                    }.font(.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, 3)
                            }
                        }
                    } header: { Text(app.date.formatted(date: .long, time: .omitted)) }
                }
            }
            .navigationTitle("记录")
            .onAppear { mode = initialMode }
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
    private func pinSegment(_ sm: SummBody, at ms: Int) async {
        struct Response: Decodable { let ok: Bool }
        let cleanGist = sm.gist.replacingOccurrences(of: "**", with: "")
        let cleanPts = (sm.points ?? []).map { "• " + $0.replacingOccurrences(of: "**", with: "") }
        let body = ([cleanGist] + cleanPts).filter { !$0.isEmpty }.joined(separator: "\n")
        do {
            let r = try await V5API.send("/v1/sparks", json: [
                "quote": body,
                "title": sm.title,
                "topic": sm.topic ?? "其他",
                "t": ms,
                "saved": true,
                "origin": "manual"
            ], as: Response.self)
            if r.ok { pinned.insert("\(ms)") }
        } catch {}
    }
    private func load() async {
        let date = app.date, demo = app.demoDay
        if demo {
            await app.refresh()
            lines = (Demo.day(for: date)?.segments ?? []).flatMap(\.lines).sorted { $0.t > $1.t }
            return
        }
        guard link.paired else { return }
        async let refreshScenes: Void = app.refresh()
        if let st = try? await Server.call("/v1/status"), let q = st["queued"] as? Int { queued = q }
        let key = "journal-" + app.dateKey
        if lines.isEmpty, let cached = Cache.load(key, as: [Line].self) { lines = cached.0 }
        busy = true
        defer { busy = false }
        let start = Calendar.current.startOfDay(for: date)
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { _ = await refreshScenes; return }
        var cursor: String?
        var result = [Line]()
        do {
            repeat {
                let page = try await Server.lines(from: Int(start.timeIntervalSince1970*1000), to: Int(end.timeIntervalSince1970*1000), after: cursor)
                try Task.checkCancellation()
                result += page.0; cursor = page.1
            } while cursor != nil
            guard app.date == date, !app.demoDay else { _ = await refreshScenes; return }
            lines = result.sorted { $0.t > $1.t }; error = nil
            if let data = try? JSONEncoder().encode(lines) { Cache.save(key, data) }
        } catch {
            if !Task.isCancelled && app.date == date { self.error = "无法刷新，请检查 Mac 连接。已缓存的记录仍可查看。" }
        }
        _ = await refreshScenes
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
                Headset.shared.prepareForLocalPlayback()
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
    @State private var activeTopic: String? = nil
    @State private var search = ""
    @State private var ask = false
    @State private var synthesis = false
    @State private var rescue = false
    @State private var insight: Insight?
    @State private var seed = ""

    private var rawEntries: [SparkItem] {
        (saved ? model.saved : model.recent)?.sparks ?? []
    }
    private var topics: [String] {
        var seen = Set<String>(), out = [String]()
        for sp in rawEntries {
            let tp = (sp.topic ?? "").trimmingCharacters(in: .whitespaces)
            if !tp.isEmpty, tp != "其他", tp != "日常", !seen.contains(tp) { seen.insert(tp); out.append(tp) }
        }
        return out
    }
    private var entries: [SparkItem] {
        rawEntries.filter { sp in
            let topicOK = activeTopic == nil || sp.topic == activeTopic
            let searchOK = search.isEmpty || (sp.title + sp.quote + (sp.topic ?? "")).localizedCaseInsensitiveContains(search)
            return topicOK && searchOK
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if app.demoDay {
                        Label("演示灵感", systemImage: "info.circle").font(.subheadline).foregroundStyle(V5.sub)
                    }
                    if let message = model.error {
                        Text(message).font(.subheadline).foregroundStyle(V5.sub)
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading).porcelain(20)
                    }

                    // 范围切换 + 按项目主题横向粗筛（与「今日」完全同一套设计语言）
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            scopePill("最近", count: model.recent?.sparks.count ?? 0, active: !saved) { saved = false; activeTopic = nil }
                            scopePill("已收藏", count: model.saved?.sparks.count ?? 0, active: saved) { saved = true; activeTopic = nil }
                            Spacer()
                        }
                        if !topics.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(topics, id: \.self) { tp in
                                        let on = activeTopic == tp
                                        Button { withAnimation(.easeInOut(duration: 0.18)) { activeTopic = on ? nil : tp } } label: {
                                            Text("#\(tp)").font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(on ? V5.bg : V5.accent)
                                                .padding(.horizontal, 11).padding(.vertical, 6)
                                                .background(on ? AnyShapeStyle(V5.accent) : AnyShapeStyle(V5.accentSoft), in: Capsule())
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    // 跨天洞察总结卡（仅「最近」视图显示）
                    if !saved, search.isEmpty, activeTopic == nil, let items = model.insights?.insights, !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles").font(.subheadline.weight(.semibold)).foregroundStyle(V5.accent)
                                Text("跨天洞察").font(.system(size: 14, weight: .bold)).foregroundStyle(V5.ink)
                                Spacer()
                                Text("\(items.count) 条").font(.caption).foregroundStyle(V5.faint)
                            }
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { Divider().overlay(Color.white.opacity(0.08)) }
                                Button { insight = item } label: {
                                    HStack(alignment: .center, spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(V5.ink).multilineTextAlignment(.leading)
                                            if let sub = item.sub, !sub.isEmpty {
                                                Text(sub).font(.system(size: 12.5)).foregroundStyle(V5.sub).lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 4)
                                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(V5.faint)
                                    }.padding(.vertical, 4).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).porcelain(20)
                    }

                    // 灵感库卡片流（一段一段的独立 20pt 大卡片）
                    if entries.isEmpty {
                        VStack(spacing: 12) {
                            FeatureIcon(symbol: "lightbulb")
                            Text(search.isEmpty ? (saved ? "还没有收藏的灵感" : "还没有灵感") : "没有匹配的灵感")
                                .font(.headline).foregroundStyle(V5.ink)
                            Text(search.isEmpty ? (saved ? "点卡片右上角星标，或在「今日」整段摘入灵感库。" : "在「今日」点进任意一段，点击「整段摘进灵感库」。") : "换个关键词试试。")
                                .font(.subheadline).foregroundStyle(V5.sub).multilineTextAlignment(.center)
                        }.padding(28).frame(maxWidth: .infinity).porcelain(20)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(entries) { sp in
                                ideaCard(sp)
                            }
                        }
                        if !saved {
                            Text("最近灵感保留 48 小时，收藏后长期保留。").font(.caption).foregroundStyle(V5.faint).frame(maxWidth: .infinity, alignment: .center).padding(.top, 4)
                        }
                    }
                }.padding(.horizontal, 16).padding(.vertical, 10).padding(.bottom, 28)
            }
            .background(V5Background())
            .navigationTitle("灵感")
            .searchable(text: $search, prompt: "搜索灵感或主题")
            .toolbar {
                Menu {
                    Button("提问", systemImage: "text.bubble") { seed = ""; ask = true }
                    Button("汇总收藏", systemImage: "doc.text") { synthesis = true }
                    Button("查看已过滤的灵感", systemImage: "line.3.horizontal.decrease.circle") { rescue = true }
                } label: { Image(systemName: "ellipsis").font(.title3).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.white.opacity(0.11), in: Circle()).accessibilityLabel("更多操作") }
                .disabled(!link.paired && !app.demoDay)
            }
            .task(id: String(app.demoDay) + String(link.paired)) {
                model.error = nil
                if !link.paired && !app.demoDay {
                    model.insights = nil; model.saved = nil; model.recent = nil
                } else {
                    await model.load()
                }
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
                        Button("继续提问") {
                            seed = item.title
                            insight = nil
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { ask = true }
                        }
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
                    }.navigationTitle("洞察详情").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { insight = nil } }
                }
            }
        }
    }

    private func scopePill(_ label: String, count: Int, active: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.18)) { action() } } label: {
            Text(count > 0 ? "\(label) \(count)" : label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? V5.bg : V5.sub)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(active ? AnyShapeStyle(V5.ink) : AnyShapeStyle(V5.card), in: Capsule())
                .overlay(Capsule().strokeBorder(active ? .clear : V5.border, lineWidth: 0.5))
        }.buttonStyle(.plain)
    }

    private func ideaCard(_ sp: SparkItem) -> some View {
        NavigationLink {
            IdeaDetail(item: sp, model: model)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    if let tp = sp.topic, !tp.isEmpty, tp != "其他", tp != "日常" {
                        V5Chip(text: "#\(tp)", color: V5.accent, bg: V5.accentSoft)
                    }
                    if let when = sp.when, !when.isEmpty {
                        Text(when).font(.system(size: 11.5)).foregroundStyle(V5.faint).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button { Task { await model.star(sp) } } label: {
                        Image(systemName: sp.saved ? "star.fill" : "star")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(sp.saved ? .orange : V5.faint)
                            .padding(4)
                    }.buttonStyle(.plain)
                }
                Text(sp.title).font(.system(size: 16, weight: .bold)).foregroundStyle(V5.ink).multilineTextAlignment(.leading).lineLimit(2)
                if sp.quote != sp.title {
                    Text(sp.quote).font(.system(size: 13.5)).foregroundStyle(V5.sub).lineSpacing(3).multilineTextAlignment(.leading).lineLimit(4)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).porcelain(20)
        }.buttonStyle(.plain)
    }
}

private struct IdeaDetail: View {
    let item: SparkItem
    @ObservedObject var model: SummaryModel
    @EnvironmentObject var ear: Headset
    @Environment(\.dismiss) var dismiss
    @StateObject private var player = ClipPlayer()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if let tp = item.topic, !tp.isEmpty, tp != "其他", tp != "日常" {
                            V5Chip(text: "#\(tp)", color: V5.accent, bg: V5.accentSoft)
                        }
                        if let when = item.when { Text(when).font(.caption).foregroundStyle(V5.faint) }
                        Spacer()
                    }
                    Text(item.title).font(.system(size: 20, weight: .bold)).foregroundStyle(V5.ink)
                    Text(item.quote).textSelection(.enabled).font(.system(size: 15)).foregroundStyle(V5.ink.opacity(0.88)).lineSpacing(4)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).porcelain(20)

                VStack(spacing: 0) {
                    Button { Task { await model.star(item); dismiss() } } label: {
                        SettingsRow(icon: item.saved ? "star.slash" : "star", tint: .orange, title: item.saved ? "取消收藏" : "收藏到灵感库")
                    }.buttonStyle(.plain)
                    if let a = item.t_ms, let d = item.dur_ms {
                        Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 44)
                        Button { player.toggle(id: item.id, a: a, b: a+d) } label: {
                            SettingsRow(icon: player.playing == nil ? "play.fill" : "stop.fill", tint: .blue, title: player.playing == nil ? "回听原声" : "停止回听")
                        }.buttonStyle(.plain).disabled(ear.active || DemoV5.on)
                    }
                    Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 44)
                    ShareLink(item: item.quote) {
                        SettingsRow(icon: "square.and.arrow.up", tint: .blue, title: "分享文字")
                    }
                }.porcelain(20)
            }.padding(16)
        }
        .background(V5Background())
        .navigationTitle("灵感详情").navigationBarTitleDisplayMode(.inline)
        .onDisappear { player.stopPlayback() }
    }
}

/// 统一对齐的设置行：固定 24pt 左侧图标槽位，保证文字左缘绝对对齐
private struct SettingsRow: View {
    let icon: String
    var tint: Color = .blue
    let title: String
    var value: String? = nil
    var chevron: Bool = false
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 24, alignment: .center)
            Text(title).font(.system(size: 16)).foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let value { Text(value).font(.system(size: 15)).foregroundStyle(.secondary) }
            if chevron { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(uiColor: .tertiaryLabel)) }
        }.padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
    }
}

struct Preferences: View {
    @EnvironmentObject var ear: Headset
    @ObservedObject private var calSync = ProjectCalendarSync.shared
    @EnvironmentObject var link: ServerLink
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var pendant: Pendant
    @AppStorage("usePendant") private var usesPendant = false
    @State private var pairing = false
    @State private var diagnostics = false
    @StateObject private var obs = ObsModel()

    private func groupTitle(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(V5.faint).padding(.leading, 8).padding(.top, 4)
    }
    private var rowDivider: some View {
        Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 52)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 顶部设备卡片（统一 20pt 圆角）
                    VStack(spacing: 0) {
                        HStack(spacing: 14) {
                            FeatureIcon(symbol: usesPendant ? "dot.radiowaves.left.and.right" : "headphones")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(usesPendant ? pendant.name : (Config.demo ? "FreeClip 2" : ear.name)).font(.headline)
                                Text(usesPendant ? "余音吊坠" : "FreeClip 2 · " + ear.status).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }.padding(16)
                        rowDivider
                        if usesPendant {
                            Button { pairing = true } label: {
                                SettingsRow(icon: "dot.radiowaves.left.and.right", title: "管理吊坠", chevron: true)
                            }.buttonStyle(.plain)
                        } else {
                            Button { ear.forget(); app.tab = 0 } label: {
                                SettingsRow(icon: "arrow.triangle.2.circlepath", title: "重新选择耳机")
                            }.buttonStyle(.plain).disabled(ear.active || app.demoDay)
                            rowDivider
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 12) {
                                    Image(systemName: "lock.fill").font(.system(size: 16, weight: .medium)).foregroundStyle(.blue).frame(width: 24, alignment: .center)
                                    Toggle("录音防劫持锁定", isOn: $ear.lockMode).font(.system(size: 16))
                                }
                                Text("开启后刷视频、收提示音不会打断录音；想听高音质媒体时可在灵动岛一键暂让。")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .padding(.leading, 36)
                            }.padding(.horizontal, 16).padding(.vertical, 10)
                            rowDivider
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 12) {
                                    Image(systemName: "calendar.badge.clock").font(.system(size: 16, weight: .medium)).foregroundStyle(.blue).frame(width: 24, alignment: .center)
                                    Toggle("项目跨度同步到系统日历", isOn: $calSync.enabled).font(.system(size: 16))
                                }
                                HStack {
                                    Text(calSync.statusText.isEmpty ? "在苹果日历建独立「余音 · 项目」日历，展示各项目跟进跨度。" : calSync.statusText)
                                        .font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    if calSync.enabled {
                                        Button(calSync.syncing ? "同步中…" : "立即同步") {
                                            Task { await calSync.sync(force: true) }
                                        }.font(.caption.weight(.semibold)).disabled(calSync.syncing)
                                    }
                                }.padding(.leading, 36)
                            }.padding(.horizontal, 16).padding(.vertical, 10)
                        }
                    }.porcelain(20)

                    groupTitle("同步与存储")
                    VStack(spacing: 0) {
                        NavigationLink { ServiceView() } label: {
                            SettingsRow(icon: "desktopcomputer", title: "Mac", value: link.summary.0, chevron: true)
                        }.buttonStyle(.plain)
                        rowDivider
                        HStack(spacing: 12) {
                            Image(systemName: "antenna.radiowaves.left.and.right").font(.system(size: 16, weight: .medium)).foregroundStyle(.blue).frame(width: 24, alignment: .center)
                            Toggle("允许使用蜂窝数据", isOn: $link.cellularOK).font(.system(size: 16))
                        }.padding(.horizontal, 16).padding(.vertical, 9)
                        rowDivider
                        NavigationLink { KeepView() } label: {
                            SettingsRow(icon: "archivebox", title: "原始录音保留时间", chevron: true)
                        }.buttonStyle(.plain)
                    }.porcelain(20)

                    groupTitle("识别与整理")
                    VStack(spacing: 0) {
                        NavigationLink { EngineView() } label: {
                            SettingsRow(icon: "waveform", title: "转写引擎", chevron: true)
                        }.buttonStyle(.plain)
                        rowDivider
                        NavigationLink { VoiceView() } label: {
                            SettingsRow(icon: "person.wave.2", title: "我的声音", chevron: true)
                        }.buttonStyle(.plain)
                        rowDivider
                        NavigationLink { FocusRulesView() } label: {
                            SettingsRow(icon: "sparkles", title: "总结与专注规则", chevron: true)
                        }.buttonStyle(.plain)
                    }.porcelain(20)

                    groupTitle("通用与诊断")
                    VStack(spacing: 0) {
                        NavigationLink { PushView() } label: {
                            SettingsRow(icon: "bell", title: "通知", chevron: true)
                        }.buttonStyle(.plain)
                        rowDivider
                        NavigationLink { SourcesView() } label: {
                            SettingsRow(icon: "square.stack", title: "其他数据来源", chevron: true)
                        }.buttonStyle(.plain)
                        rowDivider
                        NavigationLink { LanguageView() } label: {
                            SettingsRow(icon: "globe", title: "语言", chevron: true)
                        }.buttonStyle(.plain)
                        rowDivider
                        Button { diagnostics = true } label: {
                            SettingsRow(icon: "stethoscope", title: "服务诊断", chevron: true)
                        }.buttonStyle(.plain)
                        rowDivider
                        HStack(spacing: 12) {
                            Image(systemName: "eye").font(.system(size: 16, weight: .medium)).foregroundStyle(.blue).frame(width: 24, alignment: .center)
                            Toggle("浏览演示数据", isOn: $app.demoDay).font(.system(size: 16))
                                .disabled(ear.active || (usesPendant && pendant.link == .connected && !pendant.paused))
                                .onChange(of: app.demoDay) { app.day = nil; app.todayData = nil; Task { await app.refresh() } }
                        }.padding(.horizontal, 16).padding(.vertical, 9)
                        rowDivider
                        SettingsRow(icon: "info.circle", tint: .secondary, title: "版本", value: AboutView.version)
                    }.porcelain(20)
                }.padding(.horizontal, 16).padding(.vertical, 10).padding(.bottom, 28)
            }
            .background(V5Background())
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
                        }.padding(18).porcelain(20)
                    }.buttonStyle(.plain)
                }.padding(20).frame(minHeight: g.size.height)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.black.ignoresSafeArea()).tint(.white)
        .sheet(isPresented: $history) { PipelineView().tint(V5.accent) }
        .sheet(isPresented: $pairing) { LinkSheet().tint(.blue) }
        .onReceive(NotificationCenter.default.publisher(for: .tourCommand)) { n in
            guard let cmd = n.object as? String else { return }
            if cmd == "openPipeline" { history = true }
            else if cmd == "closePipeline" { history = false }
        }
    }
}
