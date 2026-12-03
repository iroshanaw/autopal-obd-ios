import Foundation

/// "When were the fault codes last cleared?" (CAPABILITY-MODEL §5). Every input is optional; the car may report none.
/// Rule (provisional, mechanical engineer to confirm): cleared recently when distance since clear < 200 km,
/// or warm-ups since clear < 10, or 2 or more readiness monitors are incomplete. Same as Android `CodeHistory.kt`.
public struct CodeHistory: Sendable, Equatable {
    /// `0131`, km.
    public var distanceSinceClearKm: Double?
    /// `0130`; 255 means "255 or more" (`warmupsAtLeast255`).
    public var warmupsSinceClear: Int?
    /// `014E`, minutes.
    public var timeSinceClearMin: Double?
    /// Incomplete readiness monitors from `0101`; nil when readiness is unknown.
    public var incompleteMonitors: Int?
    /// Mode `0A` permanent codes; nil when not read.
    public var permanentCodes: Int?

    public static let recentKm = 200.0
    public static let recentWarmups = 10
    public static let recentIncompleteMonitors = 2

    public init(distanceSinceClearKm: Double? = nil, warmupsSinceClear: Int? = nil, timeSinceClearMin: Double? = nil,
                incompleteMonitors: Int? = nil, permanentCodes: Int? = nil) {
        self.distanceSinceClearKm = distanceSinceClearKm; self.warmupsSinceClear = warmupsSinceClear
        self.timeSinceClearMin = timeSinceClearMin; self.incompleteMonitors = incompleteMonitors
        self.permanentCodes = permanentCodes
    }

    public var warmupsAtLeast255: Bool { warmupsSinceClear == 255 }

    /// True when at least one input is known; otherwise the feature is "Not reported by this car".
    public var isPresent: Bool {
        distanceSinceClearKm != nil || warmupsSinceClear != nil || timeSinceClearMin != nil ||
            incompleteMonitors != nil || permanentCodes != nil
    }

    public var clearedRecently: Bool {
        if let d = distanceSinceClearKm, d < Self.recentKm { return true }
        if let w = warmupsSinceClear, w < Self.recentWarmups { return true }
        if let m = incompleteMonitors, m >= Self.recentIncompleteMonitors { return true }
        return false
    }

    /// Builds the history from snapshot values (readings.json ids) and readiness; nil when nothing is known.
    public static func from(values: [String: Double], readiness: ReadinessStatus?, permanentDtcs: [String]?) -> CodeHistory? {
        let h = CodeHistory(
            distanceSinceClearKm: values["distance_since_clear"],
            warmupsSinceClear: values["warmups_since_clear"].map { Int($0) },
            timeSinceClearMin: values["time_since_clear"],
            incompleteMonitors: readiness.map { Set($0.incomplete).count },
            permanentCodes: permanentDtcs?.count
        )
        return h.isPresent ? h : nil
    }
}
