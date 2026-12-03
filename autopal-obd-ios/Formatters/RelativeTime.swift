import Foundation

/// "just now", "5 min ago", "3 h ago", "yesterday", "2 days ago" — same as Android `relativeAgo`.
public enum RelativeTime {
    public static func ago(_ date: Date, now: Date = Date()) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch minutes {
        case ..<1: return "just now"
        case ..<60: return "\(minutes) min ago"
        case ..<(60 * 24): return "\(minutes / 60) h ago"
        case ..<(60 * 48): return "yesterday"
        default: return "\(minutes / (60 * 24)) days ago"
        }
    }
}
