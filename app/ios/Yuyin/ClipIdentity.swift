import Foundation

enum ClipIdentity {
    static func isModel(_ name: String) -> Bool {
        let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
        return ["huaweifreeclip2", "freeclip2", "btft0027"].contains(key)
    }

    static func nameMatches(_ names: [String?], _ selected: String) -> Bool {
        !selected.isEmpty && names.contains { $0?.localizedCaseInsensitiveCompare(selected) == .orderedSame }
    }
}
