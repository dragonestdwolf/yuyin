import AVFoundation
import EventKit
import SwiftUI
import UserNotifications

/// 第四栏：设置 v5（用户 12-08 定稿，原型 design/v5-settings）：顶部「系统观测与运行态」主卡（点开全量观测台），
/// 下面三组瓷白卡片：专注与 AI / 采集与识别 / 硬件、传输与外观。0.16 的功能一样不少（14 项数据来源、推送、声纹、引擎、测速、流量、留存、外观、演示）；
/// 旧的「AI 总结」（5 张卡片、次日清空）换成「AI 与专注规则」。
struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var link: ServerLink
    @EnvironmentObject var context: ContextCollector
    @EnvironmentObject var pendant: Pendant
    @EnvironmentObject var headset: Headset
    @ObservedObject private var calSync = ProjectCalendarSync.shared
    @ObservedObject private var watch = WatchLink.shared
    @AppStorage("finish") private var finish = "white"
    @AppStorage("push_card") private var pushCard = true
    @AppStorage("push_dev") private var pushDev = true
    @StateObject private var obs = ObsModel()
    @State private var showObs = Config.argText("-open") == "obs"
    /// 截图、调试用：启动参数 -open src | push | ai | voice | asr | home | keep | about | hw | lang | obs 直接进那一页。
    @State private var path: [String] = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-open"), i + 1 < a.count, a[i + 1] != "obs" else { return [] }
        return [["svc": "home", "eng": "asr"][a[i + 1]] ?? a[i + 1]]
    }()
    static let finishes: [(String, String, Color)] = [("white", String(localized: "陶瓷白"), Color(red: 0.95, green: 0.945, blue: 0.925)), ("titanium", String(localized: "原色钛"), Color(red: 0.72, green: 0.69, blue: 0.65)),
                                                     ("silver", String(localized: "银色铝"), Color(red: 0.84, green: 0.86, blue: 0.89)), ("black", String(localized: "深空黑"), Color(red: 0.17, green: 0.18, blue: 0.22)),
                                                     ("midnight", String(localized: "午夜蓝"), Color(red: 0.15, green: 0.21, blue: 0.33)), ("ceramicblack", String(localized: "陶瓷黑"), Color(red: 0.27, green: 0.26, blue: 0.26))]

    private var voiceText: String {
        switch link.voiceEnrolled { case true?: return String(localized: "已认识"); case false?: return String(localized: "还没教"); default: return "" }
    }
    private var sourcesOn: Int { SourcesView.items.filter { $0.key == "audio" || !ContextCollector.off($0.key) }.count }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ObservabilityCard(m: obs) { showObs = true }
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section("专注与 AI") {
                    NavigationLink(value: "ai") { SettingRow(icon: "sparkles", color: V5.accent, title: "AI 与专注规则", value: String(localized: "≤3 条 · 48h")) }
                    NavigationLink(value: "push") { SettingRow(icon: "bell.fill", color: .red, title: "通知", value: pushCard || pushDev ? String(localized: "要紧的才推") : String(localized: "关了")) }
                }.listRowBackground(V5.card)
                Section("采集与识别") {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: $headset.lockMode) {
                            SettingRow(icon: "lock.fill", color: V5.accent, title: "录音防劫持锁定")
                        }
                        Text("开启后刷视频、收提示音不会打断录音；想听高音质媒体时可在灵动岛一键暂让。")
                            .font(.footnote).foregroundStyle(.secondary)
                            .padding(.leading, 42)
                    }.padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: $calSync.enabled) {
                            SettingRow(icon: "calendar.badge.clock", color: V5.blue, title: "项目跨度同步到系统日历")
                        }
                        HStack {
                            Text(calSync.statusText.isEmpty ? "在苹果日历建独立「余音 · 项目」日历，跨平台展示各项目跟进跨度。" : calSync.statusText)
                                .font(.footnote).foregroundStyle(.secondary)
                            Spacer()
                            if calSync.enabled {
                                Button(calSync.syncing ? "同步中…" : "立即同步") {
                                    Task { await calSync.sync(force: true) }
                                }.font(.footnote.weight(.semibold)).disabled(calSync.syncing)
                            }
                        }.padding(.leading, 42)
                    }.padding(.vertical, 2)
                    NavigationLink(value: "src") { SettingRow(icon: "square.stack.3d.up.fill", color: V5.blue, title: "数据来源", value: String(localized: "\(sourcesOn) 项在记")) }
                    NavigationLink(value: "voice") { SettingRow(icon: "person.wave.2", color: V5.green, title: "我的声音", value: voiceText) }
                    NavigationLink(value: "asr") { SettingRow(icon: "waveform", color: .purple, title: "转录引擎", value: link.engine == "fast" ? String(localized: "SenseVoice · 快") : String(localized: "Qwen3 · 更准")) }
                }.listRowBackground(V5.card)
                Section {
                    NavigationLink(value: "hw") { SettingRow(icon: "dot.radiowaves.left.and.right", color: V5.accent, title: "硬件", value: watch.state == .paired ? String(localized: "吊坠 · 手表") : String(localized: "吊坠")) }
                    NavigationLink(value: "home") { SettingRow(icon: "house.fill", color: .gray, title: "家里的电脑", value: link.summary.0, dot: [Color.green, .orange, .red][link.summary.1]) }
                    Toggle(isOn: $link.cellularOK) { SettingRow(icon: "antenna.radiowaves.left.and.right", color: .green, title: "用流量上传") }
                    NavigationLink(value: "keep") { SettingRow(icon: "archivebox.fill", color: .brown, title: "原始声音留多久", value: link.retainDays.map { String(localized: "\($0) 天") } ?? String(localized: "一直留着")) }
                    VStack(alignment: .leading, spacing: 10) {
                        SettingRow(icon: "paintbrush.fill", color: .cyan, title: "3D 吊坠外观", value: Self.finishes.first { $0.0 == finish }?.1 ?? "")
                        HStack(spacing: 0) {
                            ForEach(Self.finishes, id: \.0) { f in
                                Button { finish = f.0; UIImpactFeedbackGenerator(style: .light).impactOccurred() } label: {
                                    Circle().fill(f.2).frame(width: 30, height: 30)
                                        .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5))
                                        .padding(3).overlay(Circle().strokeBorder(finish == f.0 ? V5.accent : .clear, lineWidth: 2))
                                }.buttonStyle(.plain).frame(maxWidth: .infinity)
                            }
                        }
                    }.padding(.vertical, 4)
                    NavigationLink(value: "lang") { SettingRow(icon: "globe", color: V5.blue, title: "语言", value: AppLanguage.name(AppLanguage.choice)) }
                    NavigationLink(value: "about") { SettingRow(icon: "info", color: .gray, title: "关于与演示", value: AboutView.version) }
                } header: { Text("硬件、传输与外观") } footer: { VStack(spacing: 8) { PendingFooter(); Text("所有数据只传给你家里的电脑。").frame(maxWidth: .infinity) } }
                .listRowBackground(V5.card)
            }
            .scrollContentBackground(.hidden)
            .background(V5Background())
            .navigationTitle("设置")
            .navigationDestination(for: String.self) { p in
                Group {
                    switch p {
                    case "src": SourcesView()
                    case "push": PushView()
                    case "ai": FocusRulesView()
                    case "voice": VoiceView()
                    case "asr": EngineView()
                    case "home": ServiceView()
                    case "keep": KeepView()
                    case "hw": HardwareView()
                    case "lang": LanguageView()
                    default: AboutView()
                    }
                }.scrollContentBackground(.hidden).background(V5Background())
            }
            .sheet(isPresented: $showObs) { ObservabilitySheet(m: obs).presentationDetents([.large]) }
            .task { await link.refreshConfig() }
            .task { while !Task.isCancelled { if app.tab == 3 { await obs.load() }; try? await Task.sleep(nanoseconds: 60_000_000_000) } }
        }
    }
}

// MARK: 数据来源：14 样，按「吊坠 / 手机 / 手表」分组，每样一个开关（12-01 用户定的「下一批全接」）

struct SourcesView: View {
    struct Item { let group: String, key: String, icon: String, color: Color, title: String, sub: String; var new = false }
    static let items: [Item] = [
        Item(group: "吊坠 DevKit 1", key: "audio", icon: "mic.fill", color: .tint, title: String(localized: "声音"), sub: String(localized: "一直在录，转成文字、认出是谁说的")),
        Item(group: "手机", key: "loc", icon: "location.fill", color: .green, title: String(localized: "位置和路线"), sub: String(localized: "走过的路、在哪停留；停下时省电")),
        Item(group: "手机", key: "motion", icon: "figure.walk", color: .green, title: String(localized: "移动方式"), sub: String(localized: "静止、走路、驾乘、骑车")),
        Item(group: "手机", key: "wifi", icon: "wifi", color: .green, title: String(localized: "Wi-Fi 名字"), sub: String(localized: "分清家、公司、咖啡店，室内比定位准"), new: true),
        Item(group: "手机", key: "conn", icon: "headphones", color: .green, title: String(localized: "连着什么"), sub: String(localized: "耳机、车载蓝牙、在不在充电"), new: true),
        Item(group: "手机", key: "cal", icon: "calendar", color: .green, title: String(localized: "日历"), sub: String(localized: "标题、时间、参会人，对得上就直接用"), new: true),
        Item(group: "Apple Watch", key: "hr", icon: "heart.fill", color: .red, title: String(localized: "心率"), sub: String(localized: "压力和身体状态")),
        Item(group: "Apple Watch", key: "hrv", icon: "waveform.path.ecg", color: .red, title: String(localized: "心率变异性"), sub: String(localized: "压力和恢复")),
        Item(group: "Apple Watch", key: "sleep", icon: "bed.double.fill", color: .indigo, title: String(localized: "睡眠"), sub: String(localized: "入睡、起床、各阶段（要戴着睡）"), new: true),
        Item(group: "Apple Watch", key: "work", icon: "figure.run", color: .orange, title: String(localized: "锻炼"), sub: String(localized: "攀岩、跑步、打球自动成一段"), new: true),
        Item(group: "Apple Watch", key: "noise", icon: "ear.fill", color: Color(red: 0.96, green: 0.62, blue: 0.04), title: String(localized: "环境噪音"), sub: String(localized: "吵不吵，解释哪段转写不准"), new: true),
        Item(group: "Apple Watch", key: "temp", icon: "thermometer.medium", color: .pink, title: String(localized: "手腕温度"), sub: String(localized: "睡觉时测，看身体变化"), new: true),
        Item(group: "Apple Watch", key: "sun", icon: "sun.max.fill", color: .yellow, title: String(localized: "日照时间"), sub: String(localized: "在户外待了多久"), new: true),
        Item(group: "Apple Watch", key: "spo2", icon: "drop.fill", color: .cyan, title: String(localized: "血氧"), sub: String(localized: "睡觉时的血氧"), new: true),
    ]
    @EnvironmentObject var context: ContextCollector
    @AppStorage("trackSaver") private var trackSaver = true
    @State private var tick = 0                       // 开关存在 UserDefaults 里：改了让界面重画
    @State private var calDenied = EKEventStore.authorizationStatus(for: .event) == .denied

    var body: some View {
        List {
            Section {} footer: { Text("用于自动切分场景，数据仅同步至 Mac。").font(.footnote) }
            ForEach(["手机"], id: \.self) { g in
                Section(Self.groupName(g)) {
                    ForEach(Self.items.filter { $0.group == g }, id: \.key) { x in
                        row(x)
                        if x.key == "loc" && !ContextCollector.off("loc") {
                            Toggle(isOn: Binding(get: { trackSaver }, set: { trackSaver = $0; context.refreshLocation() })) { TwoLine(title: "静止省电", sub: "停留 3 分钟后降低定位频率") }.padding(.leading, 44)
                        }
                    }
                }
            }
        }
        .id(tick)
        .navigationTitle("数据来源").navigationBarTitleDisplayMode(.inline)
    }

    /// 分组名：items 里的 group 是固定的中文，只在显示时翻译
    static func groupName(_ g: String) -> String {
        switch g {
        case "吊坠 DevKit 1": return String(localized: "吊坠 DevKit 1")
        case "手机": return String(localized: "手机")
        default: return g
        }
    }

    private func status(_ k: String) -> String? {
        switch k {
        case "audio": return String(localized: "在设备页暂停")
        case "loc": return context.locationDenied ? String(localized: "权限被关了") : context.place
        case "motion": return context.motionNow.map { displayName(moveName($0) ?? "静止") }
        case "wifi": return context.wifiBlocked ? String(localized: "连着 Wi-Fi，但还读不到名字（要等下一版开权限）") : context.wifiNow ?? String(localized: "现在没连 Wi-Fi")
        case "conn": return context.connNow
        case "cal": return calDenied ? String(localized: "权限被关了，去 iPhone 设置打开") : context.calToday.map { String(localized: "今天 \($0) 件") }
        case "hr": return context.heart.map { String(localized: "\($0) 次/分") }
        default: return context.latest[k].map { String(localized: "最新 \(Self.ago($0))") }
        }
    }
    static func ago(_ d: Date) -> String {
        let m = Int(Date().timeIntervalSince(d) / 60)
        if m < 2 { return String(localized: "刚刚") }
        if m < 60 { return String(localized: "\(m) 分钟前") }
        let hm = clock(Int(d.timeIntervalSince1970 * 1000))
        if Calendar.current.isDateInToday(d) { return String(localized: "今天 \(hm)") }
        if Calendar.current.isDateInYesterday(d) { return String(localized: "昨天 \(hm)") }
        return L10n.date(d, zh: "M月d日", en: "MMMd")
    }

    @ViewBuilder private func row(_ x: Item) -> some View {
        let on = x.key == "audio" || !ContextCollector.off(x.key)
        HStack(spacing: 12) {
            Image(systemName: x.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 30).background(x.color, in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(x.title)
                    if x.new { Text("新").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Color.tint).padding(.horizontal, 5).padding(.vertical, 1).background(Color.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 4)) }
                }
                Text(x.sub).font(.footnote).foregroundStyle(Color.secondary)
                if on, let st = status(x.key) { Text(st).font(.system(size: 12, weight: .medium)).foregroundStyle(warn(x.key) ? Color.orange : Color.tint) }
            }
            Spacer(minLength: 6)
            if x.key == "audio" { EmptyView() }
            else { Toggle("", isOn: Binding(get: { on }, set: { set(x.key, $0) })).labelsHidden() }
        }
    }

    /// 状态那行要不要标橙色：权限被关了（以前按字里有没有「权限」判断，换成英文就不灵了）
    private func warn(_ k: String) -> Bool {
        switch k {
        case "loc": return context.locationDenied
        case "wifi": return context.wifiBlocked
        case "cal": return calDenied
        default: return false
        }
    }

    private func set(_ k: String, _ on: Bool) {
        UserDefaults.standard.set(!on, forKey: k + "Off")
        tick += 1
        switch k {
        case "loc": if on { context.askLocation() } else { context.refreshLocation() }
        case "motion": if on { context.pullMotion() }
        case "wifi": if on { context.pullWifi() }
        case "conn": if on { context.pullConn() }
        case "cal": if on { Task { await context.askCalendar(); calDenied = EKEventStore.authorizationStatus(for: .event) == .denied; tick += 1 } } else { context.calToday = nil }
        default: if on { context.askHealth() }
        }
    }
}

// MARK: 通知（用户 12-01 定的：要紧的总结卡片 + 设备红色问题都推；夜里 23–7 静音；每天最多 3 条）

struct PushView: View {
    @AppStorage("push_card") private var card = true
    @AppStorage("push_dev") private var dev = true
    @AppStorage("push_quiet") private var quiet = true
    @AppStorage("push_cap") private var cap = true
    @AppStorage("push_practice") private var practice = true
    @AppStorage("push_watch") private var watchNight = true
    @State private var denied = false
    @State private var sent: String?

    var body: some View {
        List {
            if denied {
                Section {
                    Button { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: {
                        Label("iPhone 设置里关了余音的通知，点这里去打开", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            }
            Section {
                Toggle(isOn: $card) { TwoLine(title: "重要卡片", sub: "待办提醒与高压力波动") }
                Toggle(isOn: $dev) { TwoLine(title: "连接异常", sub: "耳机断开或同步失败") }
            } header: { Text("推送内容") }
            Section {
                Toggle(isOn: $quiet) { TwoLine(title: "夜间静音", sub: "23:00 – 7:00 免打扰") }
                Toggle(isOn: $cap) { TwoLine(title: "每日上限 3 条", sub: "超出部分留在页内查看") }
            }
            Section {
                Button("发送测试通知") { Notifier.shared.test(); sent = String(localized: "已发送。") }
            } footer: { if let sent { Text(sent) } }
        }
        .navigationTitle("通知").navigationBarTitleDisplayMode(.inline)
        .task { denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
    }
}

// MARK: 原始声音留多久

struct KeepView: View {
    @EnvironmentObject var link: ServerLink
    @State private var ask: Int?
    var body: some View {
        List {
            Section {
                ForEach([7, 30, 0], id: \.self) { v in
                    Button { if v == 0 || v > (link.retainDays ?? .max) { set(v) } else if v != link.retainDays { ask = v } } label: {
                        HStack { Text(v == 0 ? "一直留着" : "\(v) 天").foregroundStyle(Color.primary); Spacer(); if (link.retainDays ?? 0) == v { Image(systemName: "checkmark").fontWeight(.semibold) } }
                    }
                }
            } footer: { Text("仅清理过期录音，文字永久保留。") }
        }
        .navigationTitle("原始录音保留").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("将删除超过 \(ask ?? 0) 天的原始录音（文字保留）。", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }), titleVisibility: .visible) {
            Button("只留 \(ask ?? 0) 天", role: .destructive) { if let v = ask { set(v) } }
            Button("取消", role: .cancel) {}
        }
    }
    private func set(_ v: Int) {
        let old = link.retainDays
        link.retainDays = v == 0 ? nil : v
        Task {
            do { try await Server.call("/v1/settings", method: "POST", json: ["retain_days": v == 0 ? NSNull() : v as Any]) }
            catch { link.retainDays = old }
        }
    }
}

// MARK: 语言：跟随系统 / 简体中文 / English（重新打开 App 后生效）

struct LanguageView: View {
    @State private var choice = AppLanguage.choice
    @State private var ask = false
    var body: some View {
        List {
            Section {
                ForEach(AppLanguage.options, id: \.self) { c in
                    Button { if c != choice { AppLanguage.set(c); choice = c; ask = true } } label: {
                        HStack { Text(verbatim: AppLanguage.name(c)).foregroundStyle(Color.primary); Spacer(); if choice == c { Image(systemName: "checkmark").fontWeight(.semibold) } }
                    }
                }
            } footer: { Text("切换后重启 App 生效。") }
        }
        .navigationTitle("语言").navigationBarTitleDisplayMode(.inline)
        .alert("重启生效", isPresented: $ask) {
            Button("立即关闭") { AppLanguage.closeToApply() }
            Button("稍后", role: .cancel) {}
        } message: { Text("关闭后重新打开余音即可生效。") }
    }
}

// MARK: 关于

struct AboutView: View {
    @EnvironmentObject var app: AppModel
    static var version: String {
        let i = Bundle.main.infoDictionary
        let v = i?["CFBundleShortVersionString"] as? String ?? "", b = i?["CFBundleVersion"] as? String ?? ""
        return String(localized: "\(v)（\(b)）")
    }
    var body: some View {
        List {
            Section {
                LabeledContent("版本", value: Self.version)
                LabeledContent("这台手机", value: String(Config.deviceID.prefix(8)))
            }
            Section {
                Toggle("用演示数据", isOn: Binding(get: { app.demoDay }, set: { app.demoDay = $0; app.day = nil; Task { await app.refresh() } }))
            } footer: { Text("给别人看界面时用：记录页换成一天编好的数据，不读你家里的电脑。") }
        }
        .navigationTitle("关于").navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingRow: View {
    let icon: String, color: Color, title: LocalizedStringKey
    var value = ""
    var dot: Color?
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(color, in: RoundedRectangle(cornerRadius: 7))
            Text(title).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 4)
            if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
            Text(value).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct TwoLine: View {
    let title: LocalizedStringKey, sub: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { Text(title).foregroundStyle(Color.primary); Text(sub).font(.footnote).foregroundStyle(Color.secondary) }
    }
}

/// 一块状态：大图标 + 一句话 + 一行说明。
struct StatusHero: View {
    let ok: Bool?, title: String, sub: String
    var chain: [(String, Bool)] = []
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: ok == true ? "checkmark" : ok == false ? "clock" : "person")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(ok == true ? Color.green : ok == false ? .orange : .secondary)
                .frame(width: 44, height: 44).background((ok == true ? Color.green : ok == false ? .orange : .gray).opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(sub).font(.subheadline).foregroundStyle(.secondary)
                if !chain.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(Array(chain.enumerated()), id: \.offset) { i, c in
                            if i > 0 { Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(.secondary) }
                            Text(c.0).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, L10n.zh ? 7 : 5).padding(.vertical, 3)
                                .background(Color.soft, in: RoundedRectangle(cornerRadius: 6)).opacity(c.1 ? 1 : 0.4).strikethrough(!c.1)
                        }
                    }.padding(.top, 4)
                }
            }
        }.padding(.vertical, 4)
    }
}

// MARK: 转录服务

struct ServiceView: View {
    @EnvironmentObject var link: ServerLink
    @EnvironmentObject var store: ChunkStore
    @EnvironmentObject var ear: Headset
    @State private var adding = false
    @State private var msg: String?
    @State private var editing = EditMode.inactive

    private var blockedByCellular: Bool { link.active != nil && link.expensive && !link.cellularOK && link.active?.kind != "lan" }

    private var hero: StatusHero {
        let engine = link.engine == "fast" ? "SenseVoice" : "Qwen3-ASR"
        let pend = String(localized: "吊坠"), phone = String(localized: "手机"), net = String(localized: "网络"), home = String(localized: "家里的电脑")
        if !link.paired {
            return StatusHero(ok: false, title: String(localized: "还没配对"), sub: String(localized: "点家里的电脑给的配对链接，或者复制后在下面粘贴。在这之前声音先存在手机里。"),
                              chain: [(pend, true), (phone, true), (net, false), (home, false)])
        }
        guard let a = link.active else {
            return StatusHero(ok: false, title: String(localized: "现在连不上"), sub: (link.online ? String(localized: "表里的地址都没回应。") : String(localized: "没有网络。")) + String(localized: "声音先存在手机里，能连上时自动接着传。"),
                              chain: [(pend, true), (phone, true), (net, false), (home, false)])
        }
        let via = a.kind == "lan" ? "Wi-Fi" : String(localized: "公网")
        if blockedByCellular {
            return StatusHero(ok: false, title: String(localized: "能连上，但没开流量上传"), sub: String(localized: "声音先存在手机里，连上 Wi-Fi 再传。想现在传，回上一页打开「用流量上传」。"),
                              chain: [(pend, true), (phone, true), (via, false), (home, false)])
        }
        var ms = ""
        if case .ok(let v) = link.probes[a.id] { ms = " · " + String(localized: "\(v) 毫秒") }
        let host = URL(string: a.url)?.host ?? a.url
        return StatusHero(ok: true, title: a.kind == "lan" ? String(localized: "正在用：家里 Wi-Fi 直连") : String(localized: "正在用：公网"),
                          sub: String(localized: "\(host)\(ms) · 引擎 \(engine)"), chain: [(pend, true), (phone, true), (via, true), (home, true)])
    }

    var body: some View {
        List {
            Section { LabeledContent("连接状态", value: link.summary.0) }
            Section("怎么连") {
                choice("auto", "自动", "在家走 Wi-Fi，出门走公网，不用手动切")
                choice("lan", "只在家里 Wi-Fi 传", "出门先存手机，回家再传")
                choice("wan", "只走公网", nil)
            }
            Section {
                ForEach(link.endpoints) { e in row(e) }
                    .onDelete { link.endpoints.remove(atOffsets: $0) }
                    .onMove { link.endpoints.move(fromOffsets: $0, toOffset: $1) }
                Button("添加地址…") { adding = true }
            } header: { Text("地址（从上往下试，哪个先通用哪个）") } footer: { Text("换网络时自动重新试一遍。左滑删除；点右上角「编辑」拖动改顺序。") }
            Section {
                LabeledContent("钥匙", value: link.paired ? String(localized: "已保存在钥匙串") : String(localized: "还没有"))
                Button("粘贴配对链接") {
                    guard let s = UIPasteboard.general.string, s.contains("yuyin://pair") else { msg = String(localized: "剪贴板里没有配对链接。"); return }
                    msg = String(localized: "在配对…")
                    Task { let r = await link.pair(link: s); msg = String(localized: "\(r)。") }
                }
            } footer: { Text(msg ?? String(localized: "配对链接由家里的电脑给出，一次有效。每台手机有自己的钥匙，丢了可以单独作废。")) }
            Section {
                Toggle(isOn: $link.follow) { TwoLine(title: "跟着家里的电脑更新", sub: "电脑换了地址，手机下次连上时自动改这张表") }
            }
            Section {
                Button(link.testing ? "在试…" : "全部测试一遍") { Task { await link.probeAll(); store.kick(); ear.store.kick() } }.disabled(link.testing)
            }
        }
        .navigationTitle("转录服务").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button(editing.isEditing ? "完成" : "编辑") { withAnimation { editing = editing.isEditing ? .inactive : .active } } }
        .environment(\.editMode, $editing)
        .sheet(isPresented: $adding) { AddEndpointSheet() }
    }

    private func choice(_ v: String, _ title: LocalizedStringKey, _ sub: LocalizedStringKey?) -> some View {
        Button { link.policy = v } label: {
            HStack {
                if let sub { TwoLine(title: title, sub: sub) } else { Text(title).foregroundStyle(Color.primary) }
                Spacer()
                if link.policy == v { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
        }
    }

    private func row(_ e: Endpoint) -> some View {
        let p = link.probes[e.id] ?? .unknown
        let (text, color): (String, Color?) = {
            if !link.allowed(e) { return (String(localized: "没在用"), nil) }
            switch p {
            case .trying: return (String(localized: "在试…"), .gray)
            case .ok(let ms): return (String(localized: "\(ms) 毫秒"), .green)
            case .down: return (e.kind == "lan" ? String(localized: "不在这个网络") : String(localized: "连不上"), .red)
            case .unknown: return ("", nil)
            }
        }()
        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(e.name)
                    if link.active?.id == e.id { Text("正在用").font(.system(size: 11)).foregroundStyle(.green).padding(.horizontal, 6).padding(.vertical, 1).background(Color.green.opacity(0.15), in: RoundedRectangle(cornerRadius: 5)) }
                    if e.custom == true { Text("手动加的").font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                Text(e.url).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

struct AddEndpointSheet: View {
    @EnvironmentObject var link: ServerLink
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""
    @State private var key = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名字，比如 公司的电脑", text: $name)
                    TextField("https://… 或 http://192.168.…", text: $url).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    SecureField("钥匙（留空 = 用现在的）", text: $key)
                } footer: { Text("一般不用手填：点配对链接，地址和钥匙会一次填好。") }
                Section {
                    Button("保存并测试") {
                        if !key.trimmingCharacters(in: .whitespaces).isEmpty { link.setToken(key) }
                        link.add(name: name.trimmingCharacters(in: .whitespaces), url: url)
                        dismiss()
                    }.disabled(URL(string: url.trimmingCharacters(in: .whitespaces))?.host == nil)
                }
            }
            .navigationTitle("添加地址").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}

// MARK: 转录引擎

struct EngineView: View {
    @EnvironmentObject var link: ServerLink
    @State private var note: String?
    @State private var redo: String?
    @State private var redoing = false

    var body: some View {
        List {
            Section {
                pick("accurate", "更准（推荐）", "Qwen3-ASR · 中英混合准确率高，带标点")
                pick("fast", "极速", "SenseVoice · 出字最快，无标点")
            } footer: { Text(note ?? String(localized: "运行在 Mac 本地，仅对后续录音生效。")) }
            Section {
                Button("重新转写历史录音") { retranscribe() }.disabled(redoing)
            } footer: { if let redo { Text(redo) } }
        }
        .navigationTitle("转录引擎").navigationBarTitleDisplayMode(.inline)
        .task { await link.refreshConfig() }
    }

    private func pick(_ v: String, _ title: LocalizedStringKey, _ sub: LocalizedStringKey) -> some View {
        Button {
            let old = link.engine
            link.engine = v
            Task {
                do { try await Server.call("/v1/settings", method: "POST", json: ["engine": v]); note = nil }
                catch { link.engine = old; note = String(localized: "没改成：\(error.localizedDescription)。") }
            }
        } label: {
            HStack { TwoLine(title: title, sub: sub); Spacer(); if link.engine == v { Image(systemName: "checkmark").fontWeight(.semibold) } }
        }
    }

    private func retranscribe() {
        redoing = true
        Task {
            defer { redoing = false }
            do {
                try await Server.call("/v1/retranscribe?all=1", method: "POST")
                redo = String(localized: "已交给家里的电脑，在转…")
                for _ in 0..<200 {
                    try await Task.sleep(nanoseconds: 3_000_000_000)
                    guard let r = try await Server.call("/v1/status")["rebuild"] as? [String: Any] else { continue }
                    if r["running"] as? Bool == true { let done = r["done"] as? Int ?? 0, total = r["total"] as? Int ?? 0
                        redo = String(localized: "在转：第 \(done) / \(total) 段…") }
                    else { let n = r["sentences"] as? Int ?? 0; redo = String(localized: "转完了，共 \(n) 句。时间轴下拉刷新就是新的文字。"); break }
                }
            } catch { redo = String(localized: "没转成：\(error.localizedDescription)。") }
        }
    }
}

// MARK: 我的声音

struct VoiceView: View {
    enum Sheet: String, Identifiable { case teach, test, pick; var id: String { rawValue } }
    @EnvironmentObject var link: ServerLink
    @AppStorage("onlyMe") private var onlyMe = false
    @State private var enrolled: Bool?
    @State private var samples = 0
    @State private var seconds = 0.0
    @State private var today: [String: Int] = [:]
    @State private var err: String?
    @State private var sheet: Sheet? = {                      // 截图、调试用：-sheet pick | teach | test
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-sheet"), i + 1 < a.count else { return nil }
        return Sheet(rawValue: a[i + 1])
    }()
    @State private var askForget = false

    var body: some View {
        List {
            Section {
                if enrolled == true {
                    let all = today.values.reduce(0, +)
                    let mine = today["me"] ?? 0, secs = Int(seconds)
                    StatusHero(ok: true, title: String(localized: "已录入声纹"), sub: String(localized: "\(samples) 条样本 · \(secs) 秒") + (all > 0 ? String(localized: " · 今日识别 \(mine)/\(all) 句") : ""))
                } else if enrolled == false {
                    StatusHero(ok: nil, title: String(localized: "未录入声纹"), sub: String(localized: "录入后自动区分「我」和「别人」。"))
                } else {
                    StatusHero(ok: false, title: err == nil ? String(localized: "连接 Mac 中…") : String(localized: "未连接 Mac"), sub: err ?? "")
                }
            }
            Section {
                Button { sheet = .teach } label: { HStack { TwoLine(title: "现场朗读录入", sub: "戴耳机朗读 20 秒"); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary) } }
                Button { sheet = .pick } label: { HStack { TwoLine(title: "从历史录音挑选", sub: "勾选你说过的句子（至少 10 秒）"); Spacer(); Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary) } }
            } header: { Text(enrolled == true ? "补充样本" : "录入方式") }
            if enrolled == true {
                Section {
                    Button("测试声纹识别") { sheet = .test }
                    Toggle("时间流仅显示我说的话", isOn: $onlyMe)
                }
                Section { Button("清除声纹", role: .destructive) { askForget = true } }
            }
            Section {} footer: { Text("声纹特征仅保存在本地 Mac。") }
        }
        .navigationTitle("我的声音").navigationBarTitleDisplayMode(.inline)
        .task(id: link.active?.id) { await load() }               // 换了地址（或刚连上）就重新问一次
        .refreshable { await load() }
        .sheet(item: $sheet, onDismiss: { Task { await load() } }) { s in
            if s == .pick { PickSheet() } else { ListenSheet(test: s == .test) }
        }
        .confirmationDialog("忘掉之后，所有句子上的「我 / 别人」都会清掉。", isPresented: $askForget, titleVisibility: .visible) {
            Button("忘掉我的声音", role: .destructive) { Task { _ = try? await Server.call("/v1/voice", method: "DELETE"); await load() } }
            Button("取消", role: .cancel) {}
        }
    }

    private func load() async {
        for _ in 0..<12 where apiBase.value == nil { try? await Task.sleep(nanoseconds: 250_000_000) }      // 刚打开时地址还在试：等一下
        do {
            let o = try await Server.call("/v1/voice")
            enrolled = o["enrolled"] as? Bool ?? false
            samples = o["samples"] as? Int ?? 0
            seconds = o["seconds"] as? Double ?? 0
            today = o["today"] as? [String: Int] ?? [:]
            link.voiceEnrolled = enrolled
            err = nil
        } catch { enrolled = nil; err = error.localizedDescription }
    }
}

/// 现场录入（20 秒）/ 测试（5 秒）：支持 FreeClip 2 耳机与吊坠双音源。
struct ListenSheet: View {
    let test: Bool
    @EnvironmentObject var store: ChunkStore
    @EnvironmentObject var pendant: Pendant
    @EnvironmentObject var ear: Headset
    @AppStorage("usePendant") private var usesPendant = false
    @Environment(\.dismiss) private var dismiss
    @State private var n = 0
    @State private var stage = 0                 // 0 未开始 · 1 录音中 · 2 同步识别中 · 3 完成
    @State private var result = ""
    @State private var good = false
    @State private var job: Task<Void, Never>?

    private var activeStore: ChunkStore { usesPendant ? store : ear.store }
    private var activeDeviceID: String { usesPendant ? Config.deviceID : Config.deviceID + "-hfp" }
    private var total: Int { test ? 5 : 20 }
    private var blocker: String? {
        if usesPendant {
            if pendant.link != .connected { return String(localized: "请先连接吊坠。") }
            if pendant.paused { return String(localized: "请先在录音页继续录音。") }
        } else {
            if !ear.recording { return String(localized: "请先回「录音」页点击耳机盒开始录音。") }
        }
        if uploadBase.value == nil { return String(localized: "未连接到 Mac，请确认数据线或网络。") }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if !test {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("戴好耳机，自然朗读以下文字").font(.footnote).foregroundStyle(.secondary)
                            Text("今天天气不错，我打算下午出门走一走。路上先去买杯咖啡，再顺便看看有没有新到的书。晚上回来把这周的事情理一理，早点休息。")
                                .font(.system(size: 18)).lineSpacing(6).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
                        }
                    } else {
                        Text("戴好耳机，自然说 5 秒钟话。").font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
                    }
                    ZStack {
                        Circle().stroke(Color.soft, lineWidth: 9)
                        Circle().trim(from: 0, to: CGFloat(n) / CGFloat(total)).stroke(Color.tint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90)).animation(.linear(duration: 0.3), value: n)
                        VStack(spacing: 0) { Text(verbatim: "\(n)").font(.system(size: 30, weight: .bold)); Text("/ \(total) 秒").font(.caption).foregroundStyle(.secondary) }
                    }.frame(width: 132, height: 132).padding(.top, 4)
                    Group {
                        switch stage {
                        case 0: Text(blocker ?? String(localized: "点击「开始」后朗读")).foregroundStyle(blocker == nil ? Color.secondary : Color.orange)
                        case 1: Text("正在采集声音…").foregroundStyle(.secondary)
                        case 2: HStack(spacing: 8) { ProgressView(); Text("正在同步到 Mac…").foregroundStyle(.secondary) }
                        default: Label(result, systemImage: good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(good ? Color.green : .orange)
                        }
                    }.font(.subheadline).multilineTextAlignment(.center)
                    if stage == 0 || stage == 3 {
                        Button(stage == 0 ? "开始" : "重试") { job = Task { await run() } }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(blocker != nil)
                    }
                }.padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(test ? "测试声纹" : "录入声纹").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(stage == 3 && good ? "完成" : "取消") { dismiss() } } }
            .onDisappear { job?.cancel() }
        }
    }

    private func finish(_ text: String, _ ok: Bool) { result = text; good = ok; stage = 3 }

    private func run() async {
        n = 0
        let targetStore = activeStore
        guard let t0 = await targetStore.position() else { finish(String(localized: "未收到音频，请确认正在录音。"), false); return }
        stage = 1
        for i in 1...total {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            n = i
        }
        guard let t1 = await targetStore.position(), t1 - t0 > (total - 2) * 1000 else { finish(String(localized: "录音中断，请重试。"), false); return }
        stage = 2
        targetStore.flushNow()
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        var waited = 0.0
        while (targetStore.pendingMs > 0 || targetStore.uploading) && waited < 45 && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 500_000_000)
            waited += 0.5
        }
        if Task.isCancelled { return }
        if targetStore.pendingMs > 0 { let why = targetStore.lastError ?? String(localized: "同步超时"); finish(String(localized: "同步未完成（\(why)），请稍后重试。"), false); return }
        let body: [String: Any] = ["start_ms": t0, "end_ms": t1, "device": activeDeviceID]
        do {
            if test {
                let o = try await Server.call("/v1/voice/test", method: "POST", json: body, timeout: 25)
                let score = (o["score"] as? Double).map { v in String(format: "（匹配度 %.2f）", v) } ?? ""
                if o["me"] as? Bool == true { finish(String(localized: "识别为本人\(score)"), true) } else { finish(String(localized: "未匹配\(score)，建议补充样本。"), false) }
            } else {
                let o = try await Server.call("/v1/voice/enroll", method: "POST", json: body, timeout: 40)
                let added = Int(o["added_s"] as? Double ?? 0), times = o["samples"] as? Int ?? 1
                finish(String(localized: "已录入（有效 \(added) 秒，共 \(times) 份样本），历史记录正在自动重标。"), true)
            }
        } catch { finish("\(error.localizedDescription)", false) }
    }
}

/// 从最近两天的话里勾出「这几句是我说的」。
struct PickSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [Line] = []
    @State private var picked = Set<Int>()
    @State private var msg: String?
    @State private var busy = false
    @State private var loaded = false
    @State private var playing: Int?
    @State private var player: AVAudioPlayer?

    private var seconds: Int { lines.filter { picked.contains($0.id) }.reduce(0) { $0 + ($1.dur ?? 0) } / 1000 }
    private var hint: String {
        if let msg { return msg }
        if loaded && lines.isEmpty { return String(localized: "最近两天还没有够长的句子。先用「现在教」。") }
        if seconds == 0 { return String(localized: "至少挑够 10 秒。只挑你一个人在说的句子。") }
        let s = seconds
        return s < 10 ? String(localized: "已挑 \(s) 秒，再挑几句（至少 10 秒）。") : String(localized: "已挑 \(s) 秒，够了。")
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(lines) { l in
                        HStack(spacing: 12) {
                            Button { play(l) } label: {
                                Image(systemName: playing == l.id ? "speaker.wave.2.fill" : "play.fill").font(.system(size: 12))
                                    .frame(width: 30, height: 30).background(Color.soft, in: Circle())
                            }.buttonStyle(.borderless)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.text).font(.system(size: 15))
                                Text("\(day(l.t)) \(clock(l.t)) · \(max(1, (l.dur ?? 0) / 1000)) 秒").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: picked.contains(l.id) ? "checkmark.circle.fill" : "circle").font(.system(size: 22))
                                .foregroundStyle(picked.contains(l.id) ? Color.tint : Color(uiColor: .tertiaryLabel))
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { if picked.contains(l.id) { picked.remove(l.id) } else { picked.insert(l.id) }; msg = nil }
                    }
                } header: { Text("最近两天 · 点左边听一听") } footer: { Text(hint) }
            }
            .overlay { if !loaded { ProgressView() } }
            .navigationTitle("哪几句是你说的").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(busy ? "在教…" : "完成") { submit() }.disabled(seconds < 10 || busy) }
            }
            .task { await load() }
            .onDisappear { player?.stop() }
        }
    }

    private func day(_ ms: Int) -> String { Calendar.current.isDateInToday(Date(timeIntervalSince1970: Double(ms) / 1000)) ? String(localized: "今天") : String(localized: "昨天") }

    private func load() async {
        for _ in 0..<12 where apiBase.value == nil { try? await Task.sleep(nanoseconds: 250_000_000) }
        let from = Int((Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 - 86_400) * 1000)     // 今天和昨天
        let all = (try? await Server.recentLines(from: from, to: nowMs() + 60_000, minDur: 1500, limit: 80)) ?? []
        lines = all.sorted { $0.t > $1.t }
        loaded = true
    }

    private func play(_ l: Line) {
        Task {
            do {
                let data = try await Server.audio(lineID: l.id)
                Headset.shared.prepareForLocalPlayback()
                player = try AVAudioPlayer(data: data)
                player?.play()
                playing = l.id
            } catch { msg = String(localized: "放不了：\(error.localizedDescription)。") }
        }
    }

    private func submit() {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Server.call("/v1/voice/enroll", method: "POST", json: ["ids": Array(picked)], timeout: 40)
                dismiss()
            } catch { msg = String(localized: "没教成：\(error.localizedDescription)。") }
        }
    }
}

/// 「传输和存储」下面那行字：单独看着 ChunkStore（它每秒都变，别让整个设置页跟着重画）
struct PendingFooter: View {
    @EnvironmentObject var store: ChunkStore
    var body: some View {
        Text((store.pendingMs > 0 ? String(localized: "手机里还有 \(dur(store.pendingMs)) 声音没传。") : "") + String(localized: "关着「用流量上传」时，出门先存在手机里，连上 Wi-Fi 再传。"))
    }
}
