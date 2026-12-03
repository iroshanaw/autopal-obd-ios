import UIKit
import SwiftUI
import CarPlay
import AutopalCore

/// Small 270° ring images for CarPlay list rows (UI_DESIGN-iOS §7: "row image = gauge").
/// CarPlay draws the list itself, so a third-party app can only show a gauge as the row's image;
/// a full gauge dashboard needs Apple's OEM-only entitlement. Same geometry and colours as `GaugeView`
/// and the Android Auto store grid (value inside the ring, arc in the level colour).
@MainActor
enum CarPlayGaugeImage {
    enum Level { case normal, warning, critical }

    static func make(
        fraction: Double,
        value: String,
        level: Level,
        traits: UITraitCollection
    ) -> UIImage {
        let size = CPListItem.maximumImageSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = traits.displayScale > 0 ? traits.displayScale : 2
        let resolved = { (color: Color) in UIColor(color).resolvedColor(with: traits) }
        let arcColor: UIColor
        switch level {
        case .normal: arcColor = resolved(AutopalTokens.gaugeNormal)
        case .warning: arcColor = resolved(AutopalTokens.gaugeWarning)
        case .critical: arcColor = resolved(AutopalTokens.gaugeCritical)
        }
        let track = resolved(AutopalTokens.gaugeTrack)
        let ink = resolved(AutopalTokens.ink)

        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let side = min(size.width, size.height)
            let lineWidth = max(3, side * 0.11)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = side / 2 - lineWidth / 2 - 1
            let start = CGFloat.pi * 0.75            // 135°
            let span = CGFloat.pi * 1.5               // 270°

            let trackPath = UIBezierPath(arcCenter: center, radius: radius, startAngle: start, endAngle: start + span, clockwise: true)
            trackPath.lineWidth = lineWidth
            trackPath.lineCapStyle = .round
            track.setStroke()
            trackPath.stroke()

            let clamped = CGFloat(min(max(fraction, 0), 1))
            if clamped > 0 {
                let valuePath = UIBezierPath(arcCenter: center, radius: radius, startAngle: start, endAngle: start + span * clamped, clockwise: true)
                valuePath.lineWidth = lineWidth
                valuePath.lineCapStyle = .round
                arcColor.setStroke()
                valuePath.stroke()
            }

            let fontSize = side * (value.count > 3 ? 0.26 : 0.32)
            let font = UIFont(name: "Archivo-Bold", size: fontSize) ?? .monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            let text = value as NSString
            let textSize = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: center.x - textSize.width / 2, y: center.y - textSize.height / 2), withAttributes: attributes)
        }
    }

    /// SF Symbol drawn into the same square as the rings, in the level colour, so every row's
    /// title starts at the same x (CarPlay sizes row images by their aspect ratio).
    static func symbol(_ name: String, level: Level, traits: UITraitCollection) -> UIImage {
        let size = CPListItem.maximumImageSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = traits.displayScale > 0 ? traits.displayScale : 2
        let resolved = { (color: Color) in UIColor(color).resolvedColor(with: traits) }
        let tint: UIColor
        switch level {
        case .normal: tint = resolved(AutopalTokens.gaugeNormal)
        case .warning: tint = resolved(AutopalTokens.gaugeWarning)
        case .critical: tint = resolved(AutopalTokens.gaugeCritical)
        }
        let side = min(size.width, size.height)
        let config = UIImage.SymbolConfiguration(pointSize: side * 0.62, weight: .semibold)
        guard let glyph = UIImage(systemName: name, withConfiguration: config)?
            .withTintColor(tint, renderingMode: .alwaysOriginal) else { return UIImage() }
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let g = glyph.size
            glyph.draw(at: CGPoint(x: (size.width - g.width) / 2, y: (size.height - g.height) / 2))
        }
    }

    // MARK: - Readings → ring (ranges as the phone gauges; limits from HealthCheck)

    static func coolant(_ c: Double, usesFahrenheit: Bool = false, traits: UITraitCollection) -> UIImage {
        let level: Level = c >= HealthCheck.coolantCriticalC ? .critical : (c >= HealthCheck.coolantWarnC ? .warning : .normal)
        let display = usesFahrenheit ? (c * 9.0 / 5.0) + 32.0 : c
        return make(fraction: (c - 40) / (130 - 40), value: "\(Int(display.rounded()))°", level: level, traits: traits)
    }

    static func oil(_ c: Double, usesFahrenheit: Bool = false, traits: UITraitCollection) -> UIImage {
        let level: Level = c >= 135 ? .critical : (c >= 120 ? .warning : .normal)
        let display = usesFahrenheit ? (c * 9.0 / 5.0) + 32.0 : c
        return make(fraction: (c - 40) / (150 - 40), value: "\(Int(display.rounded()))°", level: level, traits: traits)
    }

    static func battery(_ v: Double, word: String, traits: UITraitCollection) -> UIImage {
        let level: Level = (word == "Not charging" || word == "Too high" || word == "Low") ? .warning : .normal
        return make(fraction: (v - 10) / (16 - 10), value: String(format: "%.1f", v), level: level, traits: traits)
    }

    static func fuel(_ f: Double, traits: UITraitCollection) -> UIImage {
        let level: Level = f <= 7 ? .critical : (f <= 15 ? .warning : .normal)
        return make(fraction: f / 100, value: "\(Int(f.rounded()))%", level: level, traits: traits)
    }

    static func slot4(readingId: String, value: Double, usesFahrenheit: Bool = false, traits: UITraitCollection) -> UIImage {
        switch readingId {
        case "fuel_level":
            return fuel(value, traits: traits)
        case "intake_air":
            let display = usesFahrenheit ? (value * 9.0 / 5.0) + 32.0 : value
            return make(fraction: (value + 20) / 100.0, value: "\(Int(display.rounded()))°", level: .normal, traits: traits)
        case "ambient":
            let display = usesFahrenheit ? (value * 9.0 / 5.0) + 32.0 : value
            return make(fraction: (value + 30) / 85.0, value: "\(Int(display.rounded()))°", level: .normal, traits: traits)
        default:
            return make(fraction: 0.5, value: "\(Int(value.rounded()))", level: .normal, traits: traits)
        }
    }
}
