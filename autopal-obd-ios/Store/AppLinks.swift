import Foundation

/// Public pages linked from Settings › About and App Store Connect.
/// Both must be live on obdla.com before submitting for review (App Review 5.1.1).
public enum AppLinks {
    /// false until obdla.com is live: Settings hides the two links (internal TestFlight beta).
    /// Set true before external TestFlight or App Store submission.
    public static let pagesAreLive = false

    public static let privacyPolicy = URL(string: "https://obdla.com/privacy")!
    public static let terms = URL(string: "https://obdla.com/terms")!
}
