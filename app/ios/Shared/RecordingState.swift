import ActivityKit
import AppIntents
import Foundation
import Security
import WidgetKit

/// 录音会话运行态（供灵动岛、锁屏 Live Activity 与桌面小组件共享）
enum RecordingMode: String, Codable, Hashable {
    case locked      // 录音中 · 防劫持锁定
    case yielded     // 暂让媒体（主动让出蓝牙切回高音质 A2DP，点一下即收回）
    case recovering  // 被通话/断连中断，等待自动续录
}

struct RecordingState: Codable {
    static let kind = "YuyinClip"
    var started: Date?
    var seconds = 0
    var level: Int?
    var measured: Date?
    var heartbeat = Date()
    var mode: RecordingMode? = nil
    var headsetName: String? = nil
    var locked: Bool? = nil

    var effectiveMode: RecordingMode? {
        if let mode { return mode }
        return started != nil ? .locked : nil
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrAccessGroup as String: Bundle.main.object(forInfoDictionaryKey: "RecordingGroup") as? String ?? "",
         kSecAttrService as String: kind, kSecAttrAccount as String: "snapshot"]
    }
    static func read() -> Self {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let state = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return state
    }
    func save(reload: Bool = true) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        let value = [kSecValueData as String: data]
        var result = SecItemUpdate(Self.query as CFDictionary, value as CFDictionary)
        if result == errSecItemNotFound {
            var q = Self.query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            result = SecItemAdd(q as CFDictionary, nil)
        }
        if result == errSecSuccess && reload { WidgetCenter.shared.reloadTimelines(ofKind: Self.kind) }
    }
}

/// 灵动岛与锁屏 Live Activity 数据契约
struct RecordingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var mode: RecordingMode
        var timerAnchor: Date?
        var elapsedSeconds: Int
        var headsetName: String
        var battery: Int?
        var locked: Bool
        var subtitle: String?
    }
}

/// 主 App 与扩展共享的轻量桥接（在 YuyinApp.init() 中注册，避免 ClipWidget 依赖主 App 模块）
@MainActor enum RecordingIntentBridge {
    static var toggleYield: (@MainActor () async -> Void)?
}

/// 灵动岛 / 桌面小组件一键切换「暂让媒体 ⇄ 收回录音」
struct ToggleRecordingYieldIntent: LiveActivityIntent, AudioPlaybackIntent {
    static var title: LocalizedStringResource = "切换录音与暂让媒体"
    static var description = IntentDescription("在锁定录音与暂让媒体之间一键切换，无需打开 App。")
    static var openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult {
        await RecordingIntentBridge.toggleYield?()
        return .result()
    }
}
