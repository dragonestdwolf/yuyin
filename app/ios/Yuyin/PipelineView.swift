import SwiftUI

struct PipelineResponse: Codable {
    struct Item: Codable, Identifiable {
        let id: String
        let source: String          // "voice" | "ag"
        let start_ms: Int
        let end_ms: Int
        let start: String
        let end: String
        let dur_min: Int
        let metric_val: Int
        let metric_unit: String
        let sub_metric: String
        let stage: Int              // 1 待传, 2 识别中, 3 待整理, 4 快整理, 5 已入库
        let stage_label: String
        let title: String
    }
    let date: String
    let total_voice_min: Int
    let total_ag_count: Int
    let inflight_count: Int
    let archived_count: Int
    let stage_counts: [String: Int]
    let items: [Item]
}

private func pHex(_ hex: UInt32) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
}

struct PipelineView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var ear: Headset
    @EnvironmentObject var store: ChunkStore
    @EnvironmentObject var link: ServerLink

    @State private var data: PipelineResponse?
    @State private var loading = false
    @State private var error: String?
    @State private var showRaw = false

    private var dateKey: String { app.dateKey }

    private var allItems: [PipelineResponse.Item] {
        var list = data?.items ?? []
        let pendingMs = ear.store.pendingMs + store.pendingMs
        if Calendar.current.isDateInToday(app.date), pendingMs > 0 {
            let mins = max(1, (pendingMs + 59_999) / 60_000)
            let nowMs = Int(Date().timeIntervalSince1970 * 1000)
            let df = DateFormatter()
            df.dateFormat = "HH:mm"
            let sStr = df.string(from: Date(timeIntervalSinceNow: -Double(pendingMs) / 1000))
            let eStr = df.string(from: Date())
            list.append(PipelineResponse.Item(
                id: "local:pending",
                source: "voice",
                start_ms: nowMs - pendingMs,
                end_ms: nowMs,
                start: sStr,
                end: eStr,
                dur_min: mins,
                metric_val: mins,
                metric_unit: "分钟",
                sub_metric: "手机本地",
                stage: 1,
                stage_label: "待传",
                title: "刚录完存在手机，连上 Mac 自动同步"
            ))
        }
        return list
    }

    private var inflightCount: Int {
        allItems.filter { $0.stage < 5 }.count
    }

    private var archivedCount: Int {
        allItems.filter { $0.stage == 5 }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    funnelCard
                    if let error, allItems.isEmpty {
                        Text(error)
                            .font(.system(size: 13.5))
                            .foregroundStyle(V5.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
                    } else if allItems.isEmpty {
                        if loading {
                            ProgressView().padding(.top, 40)
                        } else {
                            ContentUnavailableView(
                                "今天还没有记录",
                                systemImage: "waveform",
                                description: Text("开始录音或使用 Antigravity 对话后，每段处理进度会按时间顺序出现在这里。")
                            )
                            .padding(.top, 30)
                        }
                    } else {
                        bentoGrid
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 32)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("全部记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("全部原话") { showRaw = true }
                        .font(.system(size: 14, weight: .semibold))
                }
            }
            .sheet(isPresented: $showRaw) {
                History(initialMode: 1).tint(.blue)
            }
            .refreshable { await load() }
            .task(id: dateKey) { await load() }
        }
    }

    // MARK: - Top Funnel Summary Card (Unfinished bright on LEFT -> Archived quiet on RIGHT)

    private var funnelCard: some View {
        let totalMin = (data?.total_voice_min ?? 0) + (Calendar.current.isDateInToday(app.date) ? (ear.store.pendingMs + store.pendingMs) / 60_000 : 0)
        let hrs = totalMin / 60
        let rem = totalMin % 60
        let durText = hrs > 0 ? "\(hrs) 小时 \(rem) 分" : "\(rem) 分钟"
        let agCount = data?.total_ag_count ?? 0

        let c1 = allItems.filter { $0.stage == 1 }.count
        let c2 = allItems.filter { $0.stage == 2 }.count
        let c3 = allItems.filter { $0.stage == 3 }.count
        let c4 = allItems.filter { $0.stage == 4 }.count
        let c5 = allItems.filter { $0.stage == 5 }.count
        let total = max(1, allItems.count)

        let segs: [(Int, Color)] = [
            (c1, V5.accent),
            (c2, pHex(0x7872E8)),
            (c3, pHex(0x635DC9)),
            (c4, pHex(0x464182)),
            (c5, Color.white.opacity(0.14))
        ].filter { $0.0 > 0 }

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text(durText)
                    .font(.system(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(V5.ink)
                if agCount > 0 {
                    Text("· 对话 \(agCount)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(pHex(0x60A5FA))
                }
                Spacer()
                if inflightCount > 0 {
                    Text("\(inflightCount) 项处理中")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(V5.accent)
                } else if !allItems.isEmpty {
                    Text("全部已入库")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(V5.sub)
                }
            }

            // Status proportion bar: unfinished/in-flight bright on LEFT, archived dim on RIGHT
            GeometryReader { geo in
                let gap: CGFloat = 2.5
                let avail = max(0, geo.size.width - CGFloat(max(0, segs.count - 1)) * gap)
                HStack(spacing: gap) {
                    if segs.isEmpty {
                        Capsule().fill(Color.white.opacity(0.06)).frame(height: 9)
                    } else {
                        ForEach(Array(segs.enumerated()), id: \.offset) { _, s in
                            Capsule()
                                .fill(s.1)
                                .frame(width: max(8, avail * CGFloat(s.0) / CGFloat(total)), height: 9)
                        }
                    }
                }
            }
            .frame(height: 9)

            // Compact source & stage legend
            HStack(spacing: 12) {
                if c1 > 0 { statPair("待传", c1, V5.accent) }
                if c2 > 0 { statPair("识别中", c2, pHex(0x9E99FF)) }
                if c3 > 0 { statPair("待整理", c3, pHex(0x9E99FF)) }
                if c4 > 0 { statPair("快整理", c4, pHex(0x8884C4)) }
                statPair("已入库", c5, V5.sub)
                Spacer()
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Circle().fill(V5.accent).frame(width: 6, height: 6)
                        Text("录音").font(.system(size: 10.5)).foregroundStyle(V5.sub)
                    }
                    HStack(spacing: 3) {
                        Circle().fill(pHex(0x60A5FA)).frame(width: 6, height: 6)
                        Text("对话").font(.system(size: 10.5)).foregroundStyle(V5.sub)
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
    }

    private func statPair(_ lbl: String, _ n: Int, _ col: Color) -> some View {
        HStack(spacing: 3) {
            Text(lbl).font(.system(size: 11)).foregroundStyle(V5.sub)
            Text("\(n)").font(.system(size: 11.5, weight: .bold)).monospacedDigit().foregroundStyle(col)
        }
    }

    // MARK: - Chronological Dual-Source Bento Grid (Early -> Late)

    private enum BentoRow: Identifiable {
        case wide(PipelineResponse.Item)
        case pair(PipelineResponse.Item, PipelineResponse.Item?)
        var id: String {
            switch self {
            case .wide(let a): return "w:" + a.id
            case .pair(let a, let b): return "p:" + a.id + ":" + (b?.id ?? "")
            }
        }
    }

    private func isWide(_ it: PipelineResponse.Item) -> Bool {
        it.source == "voice" ? it.dur_min >= 60 : it.metric_val >= 40
    }

    private var bentoRows: [BentoRow] {
        var rows: [BentoRow] = []
        var pending: PipelineResponse.Item?
        for item in allItems {
            if isWide(item) {
                if let p = pending { rows.append(.pair(p, nil)); pending = nil }
                rows.append(.wide(item))
            } else {
                if let p = pending {
                    rows.append(.pair(p, item))
                    pending = nil
                } else {
                    pending = item
                }
            }
        }
        if let p = pending { rows.append(.pair(p, nil)) }
        return rows
    }

    private var bentoGrid: some View {
        VStack(spacing: 10) {
            ForEach(bentoRows) { row in
                switch row {
                case .wide(let item):
                    bentoTile(item, wide: true)
                case .pair(let a, let b):
                    if let b {
                        HStack(spacing: 10) {
                            bentoTile(a, wide: false)
                            bentoTile(b, wide: false)
                        }
                    } else {
                        bentoTile(a, wide: true)
                    }
                }
            }
        }
    }

    private func tilePalette(source: String, stage: Int) -> (bg: Color, fg: Color, sub: Color, badge: Color) {
        let isAG = source == "ag"
        // Inverted brightness: unfinished (1-3) = BRIGHTEST, fast (4) = MEDIUM, archived (5) = QUIET DARK
        switch stage {
        case 1, 2:
            return isAG
                ? (pHex(0x2E6FD1), .white, Color.white.opacity(0.84), .white)
                : (pHex(0x736CE6), .white, Color.white.opacity(0.84), .white)
        case 3:
            return isAG
                ? (pHex(0x2557A6), .white, Color.white.opacity(0.82), pHex(0xDCEBFF))
                : (pHex(0x5D56BD), .white, Color.white.opacity(0.82), pHex(0xECEAFF))
        case 4:
            return isAG
                ? (pHex(0x1B3152), pHex(0xE8F1FF), pHex(0x9BBCE8), pHex(0x8CC0FF))
                : (pHex(0x343061), pHex(0xF0EEFF), pHex(0xB4B0E6), pHex(0xC6C2FF))
        default: // 5: 慢思考已入库 -> calm, quiet dark card
            return isAG
                ? (Color(uiColor: .secondarySystemBackground), V5.ink, V5.sub, pHex(0x60A5FA).opacity(0.8))
                : (Color(uiColor: .secondarySystemBackground), V5.ink, V5.sub, V5.accent.opacity(0.8))
        }
    }

    private func bentoTile(_ item: PipelineResponse.Item, wide: Bool) -> some View {
        let pal = tilePalette(source: item.source, stage: item.stage)
        let isAG = item.source == "ag"

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: isAG ? "sparkles" : "waveform")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(pal.badge)
                Text("\(item.start)–\(item.end)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(pal.sub)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(item.stage_label)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(pal.badge)
                    .lineLimit(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(item.metric_val)")
                    .font(.system(size: 24, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(pal.fg)
                Text(item.metric_unit)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(pal.sub)
                if !item.sub_metric.isEmpty {
                    Text("· \(item.sub_metric)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(pal.sub.opacity(0.85))
                        .lineLimit(1)
                }
            }

            Text(item.title)
                .font(.system(size: 12))
                .foregroundStyle(pal.sub)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: wide ? 92 : 104, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(pal.bg))
    }

    // MARK: - Load

    private func load() async {
        let path = "/v1/recordings/pipeline?date=\(dateKey)"
        if let cached = V5API.cached(path, as: PipelineResponse.self) {
            data = cached
        }
        guard link.paired else { return }
        loading = true
        defer { loading = false }
        do {
            let fresh = try await V5API.get(path, as: PipelineResponse.self, timeout: 15)
            data = fresh
            error = nil
        } catch {
            if data == nil { self.error = "暂时连不上家里的电脑，稍后再试。" }
        }
    }
}
