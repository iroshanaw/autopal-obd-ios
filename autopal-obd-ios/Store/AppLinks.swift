import Foundation

/// Public pages linked from Settings › About and App Store Connect.
/// Both must be live on obdla.com before submitting for review (App Review 5.1.1).
public enum AppLinks {
    public static let privacyPolicy = URL(string: "https://obdla.com/privacy")!
    public static let terms = URL(string: "https://obdla.com/terms")!
}
