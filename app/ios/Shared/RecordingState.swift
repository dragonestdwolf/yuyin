import Foundation
import Security
import WidgetKit

struct RecordingState: Codable {
    static let kind = "YuyinClip"
    var started: Date?
    var seconds = 0
    var level: Int?
    var measured: Date?
    var heartbeat = Date()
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
