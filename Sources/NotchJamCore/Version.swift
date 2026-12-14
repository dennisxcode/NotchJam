import Foundation

/// Version numbers such as "1.2" or "v1.10.1".
public enum Version {
    /// Whether `candidate` comes after `current`. Anything unreadable is not.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let new = parts(candidate), let old = parts(current) else { return false }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0, b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func parts(_ version: String) -> [Int]? {
        let text = version.hasPrefix("v") ? String(version.dropFirst()) : version
        let parts = text.split(separator: ".").map { Int($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }
    }
}
