import SwiftUI

// MARK: - Data Models

struct ReviewCalendarData: Codable {
    struct DayBucket: Codable {
        let total: Int
        let topics: [String: Int]
    }
    struct ProjectCount: Codable, Identifiable {
        let id: String
        let segs: Int
    }
    let month: String
    let days: [String: DayBucket]
    let projects: [ProjectCount]
    let active_days: Int
    let total_segs: Int
}

struct ReviewReportData: Codable {
    struct ProgressItem: Codable, Identifiable {
        let d: String
        let text: String
        var id: String { d + "|" + text }
    }
    struct ProjectSection: Codable, Identifiable {
        let id: String
        let segs: Int
        let days: Int?
        let weeks: Int?
        let pct: Int
        let progress: [ProgressItem]?
        let decision: String?
        let open: String?
        let arc: String?
        let deliverables: [String]?
        let carryover: String?
    }
    let kind: String
    let key: String
    let title: String
    let range: String
    let total_segs: Int
    let active_days: Int
    let lead: String
    let projects: [ProjectSection]
}

// MARK: - Color Palette (Deterministic per #Project)

private func hexColor(_ hex: UInt32) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
}

private enum ReviewPalette {
    static let palette: [Color] = [
        V5.accent,                    // #8A85FF
        hexColor(0x60A5FA),           // Blue
        hexColor(0x34D399),           // Emerald
        hexColor(0xFBBF24),           // Amber
        hexColor(0xF472B6),           // Pink
        hexColor(0x22D3EE)            // Cyan
    ]
    static func color(for project: String, in all: [String]) -> Color {
        if project == "ALL" { return V5.accent }
        if let idx = all.firstIndex(of: project) {
            return palette[idx % palette.count]
        }
        return V5.accent
    }
}

private enum ReviewScope: Equatable {
    case day(Date)
    case week(start: Date, end: Date, weekNum: Int)
    case month(year: Int, month: Int)
}

// MARK: - Main View

struct ReviewView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var link: ServerLink

    @State private var displayMonth: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var scope: ReviewScope = .day(Calendar.current.startOfDay(for: Date()))
    @State private var selectedProject: String = "ALL"

    @State private var calData: ReviewCalendarData?
    @State private var report: ReviewReportData?
    @State private var loadingReport = false
    @State private var reportError: String?
    @State private var showSparks = false

    private var cal: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.firstWeekday = 2 // Monday
        c.locale = Locale(identifier: "zh_CN")
        return c
    }

    private var monthKey: String {
        let comps = cal.dateComponents([.year, .month], from: displayMonth)
        return String(format: "%04d-%02d", comps.year ?? 2026, comps.month ?? 1)
    }

    private var monthLabel: String {
        let comps = cal.dateComponents([.year, .month], from: displayMonth)
        return "\(comps.year ?? 2026) 年 \(comps.month ?? 1) 月"
    }

    private var projectIds: [String] {
        (calData?.projects ?? []).map(\.id)
    }

    private var activeTint: Color {
        ReviewPalette.color(for: selectedProject, in: projectIds)
    }

    private var reportEndpoint: String {
        switch scope {
        case .day(let d):
            return "/v1/review/report?kind=day&key=\(isoDate(d))"
        case .week(let s, let e, _):
            return "/v1/review/report?kind=week&key=\(isoDate(s))..\(isoDate(e))"
        case .month(let y, let m):
            return String(format: "/v1/review/report?kind=month&key=%04d-%02d", y, m)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    calendarCard
                    reportStream
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("回顾")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    projectFilterMenu
                    Button { showSparks = true } label: {
                        Image(systemName: "lightbulb")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(V5.ink)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color(uiColor: .secondarySystemBackground)))
                    }
                    .accessibilityLabel("灵感库")
                }
            }
            .sheet(isPresented: $showSparks) {
                NavigationStack {
                    Ideas()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showSparks = false }
                            }
                        }
                }
                .preferredColorScheme(.dark)
            }
            .task(id: monthKey) { await loadCalendar() }
            .task(id: reportEndpoint) { await loadReport(refresh: false) }
            .onReceive(NotificationCenter.default.publisher(for: .tourCommand)) { n in
                guard let cmd = n.object as? String else { return }
                if cmd == "reviewWeek", let last = weekRows.last {
                    withAnimation(.easeInOut(duration: 0.24)) {
                        scope = .week(start: last.start, end: last.end, weekNum: last.weekNum)
                    }
                } else if cmd == "reviewMonth" {
                    let c = cal.dateComponents([.year, .month], from: displayMonth)
                    withAnimation(.easeInOut(duration: 0.24)) {
                        scope = .month(year: c.year ?? 2026, month: c.month ?? 12)
                    }
                } else if cmd == "reviewFilter", let firstProj = projectIds.first {
                    withAnimation(.easeInOut(duration: 0.3)) { selectedProject = firstProj }
                }
            }
            .refreshable {
                await loadCalendar()
                await loadReport(refresh: true)
            }
        }
    }

    // MARK: - Top-right Project Filter Menu

    private var projectFilterMenu: some View {
        Menu {
            Button {
                withAnimation(.easeInOut(duration: 0.28)) { selectedProject = "ALL" }
            } label: {
                if selectedProject == "ALL" { Label("全部项目", systemImage: "checkmark") }
                else { Text("全部项目") }
            }
            if !projectIds.isEmpty {
                Divider()
                ForEach(projectIds, id: \.self) { pid in
                    Button {
                        withAnimation(.easeInOut(duration: 0.28)) { selectedProject = pid }
                    } label: {
                        if selectedProject == pid { Label("#\(pid)", systemImage: "checkmark") }
                        else { Text("#\(pid)") }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if selectedProject != "ALL" {
                    Circle().fill(activeTint).frame(width: 7, height: 7)
                }
                Text(selectedProject == "ALL" ? "全部项目" : selectedProject)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(V5.sub)
            }
            .foregroundStyle(V5.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(Color(uiColor: .secondarySystemBackground)))
        }
    }

    // MARK: - Spatial Coupled Heatmap Calendar

    private struct WeekRowData: Identifiable {
        let id: String
        let weekNum: Int
        let start: Date
        let end: Date
        let days: [Date?]
    }

    private var weekRows: [WeekRowData] {
        guard let range = cal.range(of: .day, in: .month, for: displayMonth),
              let firstDay = cal.date(from: cal.dateComponents([.year, .month], from: displayMonth)) else { return [] }
        let firstWeekday = cal.component(.weekday, from: firstDay)
        // ISO Monday=2..Sunday=1 -> leading blanks 0..6
        let leading = (firstWeekday + 5) % 7
        var flat: [Date?] = Array(repeating: nil, count: leading)
        for day in range {
            if let d = cal.date(byAdding: .day, value: day - 1, to: firstDay) { flat.append(d) }
        }
        while flat.count % 7 != 0 { flat.append(nil) }

        var rows: [WeekRowData] = []
        for idx in stride(from: 0, to: flat.count, by: 7) {
            let slice = Array(flat[idx..<idx+7])
            let anchor = slice.compactMap { $0 }.first ?? firstDay
            let wkNum = cal.component(.weekOfYear, from: anchor)
            let realDays = slice.compactMap { $0 }
            let start = realDays.first ?? anchor
            let end = realDays.last ?? anchor
            rows.append(WeekRowData(id: "\(monthKey)-W\(wkNum)-\(idx)", weekNum: wkNum, start: start, end: end, days: slice))
        }
        return rows
    }

    private var isMonthSelected: Bool {
        if case .month = scope { return true }
        return false
    }

    private var isWeekScope: Bool {
        if case .week = scope { return true }
        return false
    }

    private var calendarCard: some View {
        let comps = cal.dateComponents([.year, .month], from: displayMonth)
        let yr = comps.year ?? 2026
        let mo = comps.month ?? 1
        let today = cal.startOfDay(for: Date())
        let canGoNext = cal.compare(displayMonth, to: today, toGranularity: .month) == .orderedAscending

        return VStack(spacing: 10) {
            // Month Header + Arrows
            HStack {
                Button {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        scope = .month(year: yr, month: mo)
                    }
                } label: {
                    Text(monthLabel)
                        .font(.system(size: 15, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(isMonthSelected ? Color.white : V5.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isMonthSelected ? V5.accent : Color.white.opacity(0.06))
                        )
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 6) {
                    Button { shiftMonth(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(V5.ink)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)

                    Button { if canGoNext { shiftMonth(1) } } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(V5.ink)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .opacity(canGoNext ? 1 : 0.32)
                    .disabled(!canGoNext)
                }
            }
            .padding(.horizontal, 4)

            // Weekday Header
            HStack(spacing: 5) {
                Text("周")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(V5.faint)
                    .frame(width: 32)
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { wd in
                    Text(wd)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(V5.faint)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 3)

            // Week Rows
            VStack(spacing: 4) {
                ForEach(Array(weekRows.enumerated()), id: \.element.id) { rIdx, row in
                    let isSelRow: Bool = {
                        if case .week(_, _, let wn) = scope { return wn == row.weekNum }
                        return false
                    }()

                    HStack(spacing: 5) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                scope = .week(start: row.start, end: row.end, weekNum: row.weekNum)
                            }
                        } label: {
                            Text("W\(row.weekNum)")
                                .font(.system(size: 10.5, weight: isSelRow ? .bold : .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isSelRow ? Color.white : V5.faint)
                                .frame(width: 32, height: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(isSelRow ? V5.accent : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)

                        ForEach(Array(row.days.enumerated()), id: \.offset) { cIdx, optDate in
                            if let d = optDate {
                                dayTile(d, row: rIdx, col: cIdx, today: today)
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: 36)
                            }
                        }
                    }
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(isSelRow ? V5.accent.opacity(0.22) : Color.clear)
                    )
                    .opacity(isWeekScope && !isSelRow ? 0.38 : 1.0)
                    .animation(.easeInOut(duration: 0.24), value: scope)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.leading, 9)
        .padding(.trailing, 13)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(isMonthSelected ? hexColor(0x21202A) : Color(uiColor: .secondarySystemBackground))
        )
        .animation(.easeInOut(duration: 0.25), value: isMonthSelected)
    }

    @ViewBuilder
    private func dayTile(_ date: Date, row: Int, col: Int, today: Date) -> some View {
        let dayNum = cal.component(.day, from: date)
        let isFuture = date > today
        let isToday = cal.isDate(date, inSameDayAs: today)
        let isSelected: Bool = {
            if case .day(let sel) = scope { return cal.isDate(sel, inSameDayAs: date) }
            return false
        }()
        let segs = isFuture ? -1 : segsFor(date)
        let style = tileColors(segs: segs, isFuture: isFuture, isSelected: isSelected)

        Button {
            guard !isFuture else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                scope = .day(date)
            }
        } label: {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(style.bg)
                    .animation(.easeInOut(duration: 0.34).delay(Double(row + col) * 0.015), value: selectedProject)
                    .animation(.easeInOut(duration: 0.2), value: isSelected)
                Text("\(dayNum)")
                    .font(.system(size: 13.5, weight: isSelected ? .bold : (segs > 0 ? .semibold : .medium)))
                    .monospacedDigit()
                    .foregroundStyle(style.fg)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if isToday {
                    Capsule()
                        .fill(Color.white.opacity(0.88))
                        .frame(width: 9, height: 2)
                        .padding(.bottom, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }

    private func segsFor(_ date: Date) -> Int {
        guard let bucket = calData?.days[isoDate(date)] else { return 0 }
        if selectedProject == "ALL" { return bucket.total }
        return bucket.topics[selectedProject] ?? 0
    }

    private func tileColors(segs: Int, isFuture: Bool, isSelected: Bool) -> (bg: Color, fg: Color) {
        if isSelected { return (V5.accent, .white) }
        if isFuture { return (Color.white.opacity(0.016), V5.faint.opacity(0.36)) }
        if segs <= 0 { return (Color.white.opacity(0.04), V5.faint) }
        let maxRef: Double = selectedProject == "ALL" ? 15 : 8
        let ratio = min(1.0, Double(segs) / maxRef)
        let alpha: Double
        let fg: Color
        if ratio > 0.78 { alpha = 0.68; fg = .white }
        else if ratio > 0.50 { alpha = 0.48; fg = V5.ink }
        else if ratio > 0.25 { alpha = 0.30; fg = hexColor(0xDCE0EE) }
        else { alpha = 0.16; fg = hexColor(0xC4CAE0) }
        return (activeTint.opacity(alpha), fg)
    }

    // MARK: - Project-Centric Contextual Report Stream

    @ViewBuilder
    private var reportStream: some View {
        let rep = report
        let filteredProjects = (rep?.projects ?? []).filter { selectedProject == "ALL" || $0.id == selectedProject }
        let shownSegs = filteredProjects.reduce(0) { $0 + $1.segs }

        VStack(alignment: .leading, spacing: 11) {
            // Scope Header Bar
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 7) {
                    Text(scopeHeaderTitle)
                        .font(.system(size: 15, weight: .bold))
                    Text(scopeKindLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hexColor(0xB7B3FF))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(V5.accent.opacity(0.18)))
                }
                Spacer()
                if loadingReport {
                    ProgressView().controlSize(.small)
                } else if let rep {
                    HStack(spacing: 8) {
                        Text(scopeMetaText(rep: rep, shownSegs: shownSegs))
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(V5.sub)
                        if rep.kind != "day" {
                            Button { Task { await loadReport(refresh: true) } } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(V5.sub)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)

            if let reportError, rep == nil {
                Text(reportError)
                    .font(.system(size: 13))
                    .foregroundStyle(V5.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
            } else if let rep, filteredProjects.isEmpty {
                Text(selectedProject == "ALL" ? "这个时间段还没有有效工作记录。" : "这个时间段没有 #\(selectedProject) 的推进记录。")
                    .font(.system(size: 14))
                    .foregroundStyle(V5.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
            } else if let rep {
                // Lead Summary Card + Stacked Proportion Bar (when ALL projects)
                if selectedProject == "ALL" && !rep.lead.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        richText(rep.lead, size: 14.5)
                        if rep.kind != "day" && !rep.projects.isEmpty {
                            stackedBar(projects: rep.projects)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
                }

                // Project-by-Project Deep Cards
                ForEach(filteredProjects) { proj in
                    projectCard(proj, kind: rep.kind)
                }

                // Day Jump CTA
                if case .day(let d) = scope {
                    Button {
                        app.date = d
                        app.tab = 1
                    } label: {
                        HStack(spacing: 6) {
                            Text("进入当天时间线")
                            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(V5.accent))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            }
        }
        .animation(.easeInOut(duration: 0.22), value: selectedProject)
    }

    private func stackedBar(projects: [ReviewReportData.ProjectSection]) -> some View {
        let total = max(1, projects.reduce(0) { $0 + $1.segs })
        return VStack(alignment: .leading, spacing: 9) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(projects) { p in
                        let w = max(4, (geo.size.width - CGFloat(max(0, projects.count - 1)) * 2) * CGFloat(p.segs) / CGFloat(total))
                        Capsule()
                            .fill(ReviewPalette.color(for: p.id, in: projectIds))
                            .frame(width: w, height: 6)
                    }
                }
            }
            .frame(height: 6)

            FlowTags(items: projects) { p in
                Button {
                    withAnimation(.easeInOut(duration: 0.28)) { selectedProject = p.id }
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(ReviewPalette.color(for: p.id, in: projectIds)).frame(width: 6.5, height: 6.5)
                        Text("\(p.id) \(p.pct)%")
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(V5.sub)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func projectCard(_ p: ReviewReportData.ProjectSection, kind: String) -> some View {
        let col = ReviewPalette.color(for: p.id, in: projectIds)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 7) {
                    Circle().fill(col).frame(width: 8, height: 8)
                    Text("#\(p.id)")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(V5.ink)
                }
                Spacer()
                Text(projectStatText(p, kind: kind))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(V5.sub)
            }

            if kind == "month" {
                if let arc = p.arc, !arc.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("本月演进脉络")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(V5.faint)
                        richText(arc, size: 12.5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.04)))
                }
                if let delivs = p.deliverables, !delivs.isEmpty {
                    Text("关键交付与结论")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(V5.faint)
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(delivs, id: \.self) { line in
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(col).frame(width: 5, height: 5).padding(.top, 7)
                                richText(line, size: 13)
                            }
                        }
                    }
                }
                if let carry = p.carryover, !carry.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(V5.amber).frame(width: 5, height: 5).padding(.top, 7)
                        (Text("下月延续：").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white) + richText(carry, size: 13, tint: hexColor(0xE6D2A2)))
                    }
                    .padding(.top, 2)
                }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(p.progress ?? []) { item in
                        HStack(alignment: .top, spacing: 8) {
                            if kind == "week" && !item.d.isEmpty {
                                Text(item.d)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(V5.sub)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.07)))
                            } else {
                                Circle().fill(col).frame(width: 5, height: 5).padding(.top, 7)
                            }
                            richText(item.text, size: 13)
                        }
                    }
                    if let dec = p.decision, !dec.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(V5.accent).frame(width: 5, height: 5).padding(.top, 7)
                            (Text("\(kind == "week" ? "本周定调" : "拍板")：").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white) + richText(dec, size: 13))
                        }
                        .padding(.top, 2)
                    }
                    if let open = p.open, !open.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(V5.amber).frame(width: 5, height: 5).padding(.top, 7)
                            (Text("\(kind == "week" ? "未解卡点" : "待跟进")：").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white) + richText(open, size: 13, tint: hexColor(0xE6D2A2)))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
    }

    // MARK: - Helpers

    private var scopeHeaderTitle: String {
        switch scope {
        case .day(let d):
            let mo = cal.component(.month, from: d)
            let dy = cal.component(.day, from: d)
            let wds = ["", "日", "一", "二", "三", "四", "五", "六"]
            let wd = wds[cal.component(.weekday, from: d)]
            return "\(mo) 月 \(dy) 日 · 周\(wd)"
        case .week(_, _, let wn):
            return "W\(wn)"
        case .month(let y, let m):
            return "\(y) 年 \(m) 月"
        }
    }

    private var scopeKindLabel: String {
        switch scope {
        case .day: return "日报"
        case .week: return "周报"
        case .month: return "月报"
        }
    }

    private func scopeMetaText(rep: ReviewReportData, shownSegs: Int) -> String {
        switch scope {
        case .day: return "\(shownSegs) 段有效工作"
        case .week: return "\(rep.range) · \(shownSegs) 段"
        case .month:
            return selectedProject == "ALL"
                ? "活跃 \(rep.active_days) 天 · \(rep.total_segs) 段"
                : "\(shownSegs) 段"
        }
    }

    private func projectStatText(_ p: ReviewReportData.ProjectSection, kind: String) -> String {
        if kind == "day" { return "\(p.segs) 段" }
        if kind == "week" { return "\(p.segs) 段 · 活跃 \(p.days ?? 1) 天" }
        return "\(p.segs) 段 · \(p.pct)% · 跨 \(p.weeks ?? 1) 周"
    }

    private func richText(_ raw: String, size: CGFloat, tint: Color = hexColor(0x9BA3B4)) -> Text {
        if var attr = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            attr.foregroundColor = tint
            for run in attr.runs {
                if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                    attr[run.range].foregroundColor = .white
                }
            }
            return Text(attr).font(.system(size: size))
        }
        return Text(raw).font(.system(size: size)).foregroundStyle(tint)
    }

    private func shiftMonth(_ delta: Int) {
        guard let next = cal.date(byAdding: .month, value: delta, to: displayMonth) else { return }
        withAnimation(.easeInOut(duration: 0.22)) {
            displayMonth = next
            let c = cal.dateComponents([.year, .month], from: next)
            scope = .month(year: c.year ?? 2026, month: c.month ?? 1)
        }
    }

    private func isoDate(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    private func loadCalendar() async {
        let path = "/v1/review/calendar?month=\(monthKey)"
        if let cached = V5API.cached(path, as: ReviewCalendarData.self) {
            calData = cached
        }
        guard link.paired else { return }
        if let fresh = try? await V5API.get(path, as: ReviewCalendarData.self, timeout: 15) {
            calData = fresh
            if selectedProject != "ALL" && !fresh.projects.contains(where: { $0.id == selectedProject }) {
                selectedProject = "ALL"
            }
        }
    }

    private func loadReport(refresh: Bool) async {
        let path = reportEndpoint + (refresh ? "&refresh=1" : "")
        let cachePath = reportEndpoint
        if !refresh, let cached = V5API.cached(cachePath, as: ReviewReportData.self) {
            report = cached
            reportError = nil
        }
        guard link.paired else { return }
        loadingReport = true
        defer { loadingReport = false }
        do {
            let fresh = try await V5API.get(path, as: ReviewReportData.self, timeout: 120)
            report = fresh
            reportError = nil
        } catch {
            if report == nil { reportError = "暂时连不上家里的电脑，稍后再试。" }
        }
    }
}

// MARK: - Lightweight Wrapping Flow Layout for Proportion Legend

private struct FlowTags<Data: RandomAccessCollection, Content: View>: View where Data.Element: Identifiable {
    let items: Data
    let content: (Data.Element) -> Content

    var body: some View {
        ReviewWrapLayout(spacing: 10, lineSpacing: 6) {
            ForEach(items) { item in content(item) }
        }
    }
}

private struct ReviewWrapLayout: Layout {
    var spacing: CGFloat = 10
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + lineSpacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
        return CGSize(width: maxW.isFinite ? maxW : x, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for sub in subviews {
            let s = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + lineSpacing; rowH = 0 }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
