import SwiftUI

// MARK: 第二栏「今日」v5（用户 12-08 定稿，原型 design/v5-today）
// 顶栏只有三样：今天 · 日历月视图胶囊 · ◎ X-Ray；概览在设备页，这里首屏直接是叙事时间流。
// 每张卡：发生了什么 + 代表性原话 + 压力 / 心率 + 做得好 / 可改进；路上和短的默认折叠；没录到的诚实留白，可以「补一句」。
// X-Ray 打开时每段原地多两行：覆盖（吊坠 / 手表 / 手机）和依据（把握、几句、缺了什么）。

enum Lens: String, CaseIterable { case focus, stress, spark, all }

/// 时间流里的一项
enum StreamItem: Identifiable {
    case scene(DayScene, minor: Bool)
    case gap(Int, Int, String?)
    var id: Int {
        switch self {
        case .scene(let s, _): return s.a
        case .gap(let a, _, _): return -a
        }
    }
}

extension DayScene {
    var stress: Int? { v5?.stress }
    var social: Bool { others > 0 && talkMs >= 120_000 }
    var sparkN: Int { v5?.sparks ?? 0 }
    var hrAvg: Int? { let h = segments.compactMap(\.hr); return h.isEmpty ? nil : h.reduce(0, +) / h.count }
    var railColor: Color { isAntigravity ? V5.blue : (missing ? V5.faint : V5.tone(stress: stress, social: social)) }
    /// 「低压专注 · ♥ 66」
    var mood: (String, Color, Color) {
        if isAntigravity { return ("Antigravity", V5.blue, V5.blueSoft) }
        let hr = hrAvg.map { " · ♥ \($0)" } ?? ""
        if missing { return (String(localized: "推测"), V5.amber, V5.amberSoft) }
        if isSleep { return (String(localized: "睡觉") + hr, V5.purple, V5.purpleSoft) }
        if let s = stress, s >= 50 { return (String(localized: "压力偏高") + hr, V5.amber, V5.amberSoft) }
        if social { return (String(localized: "和人聊") + hr, V5.blue, V5.blueSoft) }
        if let s = stress, s <= 25, ms >= 30 * 60_000 { return (String(localized: "低压专注") + hr, V5.green, V5.greenSoft) }
        return (String(localized: "平稳") + hr, V5.sub, V5.cardSoft)
    }
    var whoLine: String {
        if isAntigravity { return "Antigravity · \(agTurns ?? 0) 轮对话" }
        if clear == 0 { return missing ? String(localized: "没录到说话") : String(localized: "没说话") }
        if others == 0 { return String(localized: "独白 · \(clear) 句") }
        return String(localized: "和 \(others) 人 · \(clear) 句")
    }
}

struct TodayStream: View {
    let day: DayData
    let scenes: [DayScene]
    let isToday: Bool
    @Binding var lens: Lens
    var xray: Bool
    var open: (Int) -> Void
    var fillGap: (Int, Int) -> Void
    @State private var activeTopic: String? = nil
    @State private var sourceFilter: String? = nil

    private var hasAntigravity: Bool { scenes.contains(where: \.isAntigravity) }

    private var dayTopics: [String] {
        var seen = Set<String>(), out = [String]()
        for s in scenes {
            if let tp = s.summ?.topic?.trimmingCharacters(in: .whitespaces), !tp.isEmpty, tp != "日常", tp != "其他", !seen.contains(tp) {
                seen.insert(tp); out.append(tp)
            }
        }
        return out
    }

    private var items: [StreamItem] {
        let rows = DayRows.build(scenes, wake: day.lanes?.wake, now: nowMs(), isToday: isToday)
        var out: [StreamItem] = []
        for r in rows {
            switch r {
            case .main(let s): out.append(.scene(s, minor: false))
            case .group(let l): out += l.map { .scene($0, minor: false) }
            case .minor(let l): out += l.map { .scene($0, minor: Self.isMinor($0)) }
            case .gap(let a, let b):
                let why = (day.gaps ?? []).first { $0.a < b && $0.b > a }?.why
                out.append(.gap(a, b, why))
            }
        }
        return out
    }
    /// 确定性去噪：睡觉、无录音推测、纯日常闲聊、无要点碎片均不算重点
    static func isNoise(_ s: DayScene) -> Bool {
        if s.isAntigravity { return false }
        if s.isSleep || s.missing { return true }
        let tp = (s.summ?.topic ?? "").trimmingCharacters(in: .whitespaces)
        if tp == "日常" || tp == "其他" { return true }
        let hasContent = !(s.summ?.points ?? []).isEmpty || !(s.summ?.todos ?? []).isEmpty || !tp.isEmpty
        return !hasContent
    }
    /// v5 的「折叠」：路上或不到 15 分钟、又没说几句、没有复盘和灵感的段
    static func isMinor(_ s: DayScene) -> Bool {
        if s.isAntigravity { return false }
        return isNoise(s) || ((s.isTravel || s.ms < 15 * 60_000) && s.clear < 8 && s.sparkN == 0)
    }
    private var topSet: Set<Int> {
        Set(day.day_ai?.top_ids ?? [])
    }
    private func keep(_ it: StreamItem) -> Bool {
        if let sf = sourceFilter {
            guard case .scene(let s, _) = it else { return false }
            if sf == "ag" && !s.isAntigravity { return false }
            if sf == "voice" && s.isAntigravity { return false }
        }
        if let tp = activeTopic {
            if case .scene(let s, _) = it { return s.summ?.topic == tp }
            return false
        }
        switch (lens, it) {
        case (.all, _): return true
        case (.focus, .scene(let s, _)):
            let tops = topSet
            if !tops.isEmpty { return tops.contains(s.a) }
            return !Self.isNoise(s)
        case (.focus, .gap): return false
        case (.stress, .scene(let s, _)): return (s.stress ?? 0) >= 40
        case (.spark, .scene(let s, _)): return s.sparkN > 0
        default: return false
        }
    }

    var body: some View {
        let all = items
        let shown = all.filter(keep)
        VStack(alignment: .leading, spacing: 10) {
            lensBar(all)
            if xray { XrayLine(text: xrayMeta) }
            HStack {
                Text("叙事时间流 · \(shown.filter { if case .scene = $0 { return true }; return false }.count) 段")
                Spacer()
                Text(fullDate)
            }.font(.system(size: 11.5, weight: .semibold)).foregroundStyle(V5.faint).padding(.top, 2)
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, it in
                    node(it, last: i == shown.count - 1)
                }
            }
            if shown.isEmpty {
                Text(lens == .spark ? "这天还没有带灵感的段" : lens == .stress ? "这天没有压力明显偏高的段" : "没有要看的段")
                    .font(.system(size: 13.5)).foregroundStyle(V5.sub).frame(maxWidth: .infinity).padding(.vertical, 28).porcelain(20)
            }
            let hidden = all.count - shown.count
            if hidden > 0 {
                Button { withAnimation(.easeInOut(duration: 0.2)) { activeTopic = nil; lens = .all } } label: {
                    HStack {
                        Text(lens == .focus && activeTopic == nil ? (topSet.isEmpty ? "已折叠 \(hidden) 段闲聊和空白" : "已精选 \(shown.count) 段今日重点，折叠其余 \(hidden) 段") : "还有 \(hidden) 段没显示").foregroundStyle(V5.sub)
                        Spacer()
                        Text("展开全部 ›").foregroundStyle(V5.accent).fontWeight(.semibold)
                    }.font(.system(size: 12.5)).padding(.horizontal, 14).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 16).strokeBorder(V5.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }.buttonStyle(.plain)
            }
        }
    }

    private var fullDate: String { L10n.date(dateOf(day.date), zh: "M 月 d 日 · EEE", en: "EEEMMMd") }
    private func dateOf(_ k: String) -> Date { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.date(from: k) ?? Date() }

    /// [X-RAY] 采集覆盖：吊坠 94% · 手表 98% · 手机 100% · 静坐基线 64
    private var xrayMeta: String {
        guard let l = day.lanes else { return String(localized: "[X-RAY] 这天还没有覆盖数据") }
        let span = Double(max(1, l.end - l.wake))
        func pct(_ runs: [[Int]]) -> Int { Int((Double(runs.reduce(0) { $0 + max(0, min($1[1], l.end) - max($1[0], l.wake)) }) / span * 100).rounded()) }
        return String(localized: "[透视] 醒着以来覆盖：耳机 \(pct(l.pend))% · 手机 \(pct(l.phone))%") + (day.base_hr.map { String(localized: " · 静坐基线 \($0)") } ?? "")
    }

    private func lensBar(_ all: [StreamItem]) -> some View {
        let n = all.filter { if case .scene = $0 { return true }; return false }.count
        let topics = dayTopics
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button { withAnimation(.easeInOut(duration: 0.18)) { activeTopic = nil; sourceFilter = nil; lens = .focus } } label: {
                    let on = activeTopic == nil && sourceFilter == nil && lens == .focus
                    Text("只看重点").font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? V5.bg : V5.sub)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(on ? AnyShapeStyle(V5.ink) : AnyShapeStyle(V5.card), in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? .clear : V5.border, lineWidth: 0.5))
                }.buttonStyle(.plain)
                if hasAntigravity {
                    Button { withAnimation(.easeInOut(duration: 0.18)) { activeTopic = nil; sourceFilter = sourceFilter == "voice" ? nil : "voice" } } label: {
                        let on = sourceFilter == "voice"
                        Text("语音").font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? V5.bg : V5.sub)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(on ? AnyShapeStyle(V5.ink) : AnyShapeStyle(V5.card), in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? .clear : V5.border, lineWidth: 0.5))
                    }.buttonStyle(.plain)
                    Button { withAnimation(.easeInOut(duration: 0.18)) { activeTopic = nil; sourceFilter = sourceFilter == "ag" ? nil : "ag" } } label: {
                        let on = sourceFilter == "ag"
                        Text("Antigravity").font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? V5.bg : V5.blue)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(on ? AnyShapeStyle(V5.blue) : AnyShapeStyle(V5.blueSoft), in: Capsule())
                    }.buttonStyle(.plain)
                }
                ForEach(topics, id: \.self) { tp in
                    let on = activeTopic == tp
                    Button { withAnimation(.easeInOut(duration: 0.18)) { activeTopic = on ? nil : tp } } label: {
                        Text("#\(tp)").font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? V5.bg : V5.accent)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(on ? AnyShapeStyle(V5.accent) : AnyShapeStyle(V5.accentSoft), in: Capsule())
                    }.buttonStyle(.plain)
                }
                Button { withAnimation(.easeInOut(duration: 0.18)) { activeTopic = nil; sourceFilter = nil; lens = .all } } label: {
                    let on = activeTopic == nil && sourceFilter == nil && lens == .all
                    Text("全部 \(n)").font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? V5.bg : V5.sub)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(on ? AnyShapeStyle(V5.ink) : AnyShapeStyle(V5.card), in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? .clear : V5.border, lineWidth: 0.5))
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func node(_ it: StreamItem, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                Circle().fill(dotColor(it)).frame(width: 9, height: 9).overlay(Circle().strokeBorder(V5.bg, lineWidth: 2)).shadow(color: dotColor(it).opacity(0.4), radius: 3).padding(.top, 16)
                if !last { Rectangle().fill(V5.border).frame(width: 1.5).frame(maxHeight: .infinity) }
            }.frame(width: 12)
            Group {
                switch it {
                case .scene(let s, let minor): minor ? AnyView(minorRow(s)) : AnyView(card(s))
                case .gap(let a, let b, let why): AnyView(gapCard(a, b, why))
                }
            }.padding(.bottom, 10)
        }
    }
    private func dotColor(_ it: StreamItem) -> Color {
        switch it { case .scene(let s, let minor): return minor ? V5.faint : s.railColor; case .gap: return V5.faint.opacity(0.5) }
    }

    private func minorRow(_ s: DayScene) -> some View {
        Button { open(s.a) } label: {
            HStack(spacing: 8) {
                Text(clock(s.a)).font(.system(size: 12).monospacedDigit()).foregroundStyle(V5.faint)
                Text(s.minorText).font(.system(size: 13)).foregroundStyle(V5.sub).lineLimit(1)
                Spacer()
                if xray, let c = s.cov { Text("耳机 \(Int(c.audio * 100))%").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(V5.xray) }
            }.padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
            .background(V5.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }

    private func card(_ s: DayScene) -> some View {
        let m = s.mood
        let narr: String? = s.missing ? (s.why.map { String(localized: "没录音：\($0)。说了什么不知道，只按地点和时间推测。") } ?? String(localized: "没录音。说了什么不知道，只按地点和时间推测。"))
            : s.summ?.gist ?? s.judge?.body
        return Button { open(s.a) } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(s.isAntigravity ? "\(clock(s.a)) – \(clock(s.b)) · Antigravity" : "\(clock(s.a)) – \(clock(s.b)) · \(displayName(s.name == "对话" ? (s.place ?? "对话") : s.name))").font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(V5.faint).lineLimit(1)
                    Spacer(minLength: 4)
                    if let tp = s.summ?.topic, !tp.isEmpty, tp != "日常", tp != "其他", !s.missing {
                        V5Chip(text: "#\(tp)", color: s.isAntigravity ? V5.blue : V5.accent, bg: s.isAntigravity ? V5.blueSoft : V5.accentSoft)
                    } else {
                        V5Chip(text: s.yours ? String(localized: "你写的") : m.0, color: s.yours ? V5.accent : m.1, bg: s.yours ? V5.accentSoft : m.2)
                    }
                }
                Text(s.yours ? s.doing : (s.summ?.title.isEmpty == false ? s.summ!.title : (s.isAntigravity ? (s.place ?? "Antigravity 对话") : s.doing))).font(.system(size: 16, weight: .bold)).foregroundStyle(V5.ink).lineLimit(1)
                if let tags = s.summ?.tags, !tags.isEmpty, !s.missing {
                    HStack(spacing: 6) {
                        ForEach(tags.prefix(3), id: \.self) { t in
                            Text(t).font(.system(size: 11, weight: .medium)).foregroundStyle(s.isAntigravity ? V5.blue : V5.accent)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(s.isAntigravity ? V5.blueSoft : V5.accentSoft, in: Capsule()).lineLimit(1)
                        }
                    }
                }
                if let narr { Text(narr.replacingOccurrences(of: "**", with: "")).font(.system(size: 13.5)).foregroundStyle(s.missing ? V5.amber : V5.sub).lineSpacing(2).lineLimit(2).multilineTextAlignment(.leading) }
                HStack(spacing: 6) {
                    Text(s.whoLine).font(.system(size: 11.5)).foregroundStyle(V5.faint)
                    Spacer()
                    if s.sparkN > 0 { V5Chip(text: String(localized: "✦ \(s.sparkN) 灵感"), color: V5.accent, bg: V5.accentSoft) }
                    Text(s.missing && !s.yours ? "补一句 ›" : "详情 ›").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(V5.accent)
                }.padding(.top, 1)
                if xray { xrayBox(s) }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .porcelain(20, stroke: s.missing ? V5.amber.opacity(0.35) : V5.border)
        }.buttonStyle(PressStyle())
    }

    private func fb(_ tag: LocalizedStringKey, _ text: String, _ c: Color, _ bg: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(tag).font(.system(size: 10.5, weight: .bold)).foregroundStyle(c).padding(.horizontal, 6).padding(.vertical, 2).background(bg, in: RoundedRectangle(cornerRadius: 5))
            Text(text).font(.system(size: 13)).foregroundStyle(V5.ink.opacity(0.85)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func xrayBox(_ s: DayScene) -> some View {
        let c = s.cov
        let trust = ["full": String(localized: "依据齐全"), "nopend": String(localized: "没录音 · 推测"), "nowatch": String(localized: "没心率"), "none": String(localized: "没数据")][s.trust] ?? s.trust
        // 拆成几步：写在一个表达式里，CI 上的编译器会类型检查超时
        let cover: String = c.map { String(localized: "耳机 \(Int($0.audio * 100))% · 手机 \(Int($0.phone * 100))%") } ?? "—"
        let sure: String = s.judge?.sure.map { String(localized: " · 把握 \($0)") } ?? ""
        let stress: String = s.stress.map { String(localized: " · 压力 \($0)") } ?? ""
        let basis: String = String(localized: "[依据] \(trust)") + sure + String(localized: " · \(s.clear) 句听得清") + stress
        return VStack(alignment: .leading, spacing: 3) {
            Text(String(localized: "[覆盖] ") + cover)
            Text(basis)
            if let w = s.why, s.missing { Text(String(localized: "[缺口] ") + w) }
        }
        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(V5.xray)
        .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(V5.xraySoft, in: RoundedRectangle(cornerRadius: 10))
    }

    private func gapCard(_ a: Int, _ b: Int, _ why: String?) -> some View {
        Button { fillGap(a, b) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("\(clock(a)) – \(clock(b)) · \(roughDur(b - a))").font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(V5.faint)
                    Spacer()
                    V5Chip(text: String(localized: "没有记录"))
                }
                Text(why.map { w in String(localized: "耳机\(L10n.zh && w.hasPrefix("吊坠") ? String(w.dropFirst(2)) : w)，这段不猜") } ?? String(localized: "耳机和手机这段都没有数据，不猜")).font(.system(size: 13.5)).foregroundStyle(V5.sub)
                HStack { Spacer(); Text("补一句 ›").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(V5.accent) }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20).fill(V5.card.opacity(0.45)))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(V5.border, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }.buttonStyle(.plain)
    }
}

struct XrayLine: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(V5.xray)
            .padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
            .background(V5.xraySoft, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// 日历月视图：沿用原来的月历（有记录的日子下面有点），换成 v5 的底
struct MonthCalendarSheet: View {
    let selected: Date
    let onPick: (Date) -> Void
    var body: some View {
        CalendarSheet(selected: selected, onPick: onPick).background(V5Background())
    }
}

/// 一段的原话（详情页里）：每句后面可以「+ 灵感」，存进总结页的灵感库（48 小时，收藏永久）
struct SceneLinesV5: View {
    let a: Int, b: Int
    var isAntigravity: Bool = false
    @State private var lines: [Line] = []
    @State private var next: String?
    @State private var loading = false
    @State private var saved: Set<Int> = []
    @State private var toast: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("原话").font(.system(size: 13, weight: .semibold)).foregroundStyle(V5.sub)
                Spacer()
                Text("点 ＋ 摘进灵感库").font(.system(size: 11.5)).foregroundStyle(V5.faint)
            }.padding(.bottom, 8)
            if lines.isEmpty && !loading { Text("这段没有听得清的话").font(.system(size: 13.5)).foregroundStyle(V5.faint).padding(.vertical, 8) }
            ForEach(lines.filter { $0.hide != true }) { l in
                HStack(alignment: .top, spacing: 8) {
                    Text(clock(l.t)).font(.system(size: 11).monospacedDigit()).foregroundStyle(V5.faint).frame(width: 38, alignment: .leading).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.who == "me" ? "我" : l.who == "other" ? (isAntigravity ? "Antigravity" : "别人") : "未识别").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(l.who == "me" ? V5.accent : (isAntigravity ? V5.blue : V5.faint))
                        Text(l.text).font(.system(size: 14)).foregroundStyle(l.low == true ? V5.sub : V5.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Button { Task { await spark(l) } } label: {
                        Image(systemName: saved.contains(l.id) ? "checkmark" : "plus").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(saved.contains(l.id) ? .white : V5.accent).frame(width: 24, height: 24)
                            .background(saved.contains(l.id) ? AnyShapeStyle(V5.accent) : AnyShapeStyle(V5.accentSoft), in: Circle())
                    }.buttonStyle(.plain).disabled(saved.contains(l.id))
                }.padding(.vertical, 6)
            }
            if next != nil || loading {
                Button { Task { await more() } } label: { Text(loading ? "在取…" : "再看下面的").font(.system(size: 13, weight: .semibold)).foregroundStyle(V5.accent).frame(maxWidth: .infinity).padding(.vertical, 10) }
                    .buttonStyle(.plain).disabled(loading)
            }
        }
        .padding(14).porcelain(20)
        .overlay(alignment: .top) {
            if let t = toast { Text(t).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7).background(V5.ink.opacity(0.85), in: Capsule()).offset(y: -14) }
        }
        .task { if lines.isEmpty { await more() } }
    }
    private func more() async {
        loading = true
        if let (ls, n) = try? await Server.lines(from: a, to: b, after: next, limit: 80, source: isAntigravity ? "antigravity" : nil) { lines += ls; next = n } else { next = nil }
        loading = false
    }
    private func spark(_ l: Line) async {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        do {
            struct R: Decodable { let ok: Bool }
            _ = try await V5API.send("/v1/sparks", json: ["quote": l.text, "utt": l.id, "origin": "manual"], as: R.self)
            saved.insert(l.id)
            toast = String(localized: "已摘进灵感库 · 48 小时内收藏就一直留着")
        } catch { toast = String(localized: "没存上：\(error.localizedDescription)") }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        toast = nil
    }
}
