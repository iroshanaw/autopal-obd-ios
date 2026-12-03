import SwiftUI

/// Animatable arc shape for gauge progress.
public struct GaugeArcShape: Shape, Sendable {
    public var fraction: Double
    public var startRatio: Double = 0.0
    
    public init(fraction: Double, startRatio: Double = 0.0) {
        self.fraction = fraction
        self.startRatio = startRatio
    }
    
    public var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }
    
    public nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        let totalSpan = 270.0
        let clampedStart = min(max(startRatio, 0.0), 1.0)
        let clampedEnd = min(max(fraction, 0.0), 1.0)
        guard clampedEnd > clampedStart else { return path }
        
        let startAngle = Angle.degrees(135 + (totalSpan * clampedStart))
        let endAngle = Angle.degrees(135 + (totalSpan * clampedEnd))
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        
        path.addArc(
            center: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: false
        )
        return path
    }
}

/// Environment key for adaptive gauge scale factor (UI_DESIGN-iOS §4 & §6:
/// 0.85x in narrow Split View < 300 pt, 1.0x folded, 1.45x unfolded Duo 500–839 pt).
private struct GaugeScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1.0
}

public extension EnvironmentValues {
    var autopalGaugeScale: CGFloat {
        get { self[GaugeScaleKey.self] }
        set { self[GaugeScaleKey.self] = newValue }
    }
}

/// A gauge tile displaying live vehicle readings (UI_DESIGN-iOS §4, §4a, & §6).
/// Animatable arc with AutopalMotion.medium, instantaneous numeric updates,
/// adaptive scaling per container width, and a single ring pulse animation
/// upon entering warning/critical states.
public struct GaugeView: View {
    public enum Status: Sendable, Equatable {
        case normal
        case warning
        case critical
        case stale
    }
    
    public let title: String
    public let valueText: String
    public let unitText: String
    public let fraction: Double
    public let status: Status
    public let caption: String?
    public let hasRedline: Bool
    public let redlineStartRatio: Double
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.autopalGaugeScale) private var envScale
    @State private var pulseScale: CGFloat = 1.0
    
    public var scaleFactor: CGFloat?
    
    private var effectiveScale: CGFloat {
        scaleFactor ?? envScale
    }
    
    public init(
        title: String,
        valueText: String,
        unitText: String,
        fraction: Double,
        status: Status = .normal,
        caption: String? = nil,
        hasRedline: Bool = false,
        redlineStartRatio: Double = 0.92,
        scaleFactor: CGFloat? = nil
    ) {
        self.title = title
        self.valueText = valueText
        self.unitText = unitText
        self.fraction = fraction
        self.status = status
        self.caption = caption
        self.hasRedline = hasRedline
        self.redlineStartRatio = redlineStartRatio
        self.scaleFactor = scaleFactor
    }
    
    public init(
        title: String,
        value: Double?,
        unit: String,
        minValue: Double,
        maxValue: Double,
        warningThreshold: Double? = nil,
        criticalThreshold: Double? = nil,
        isWarningBelow: Bool = false,
        decimalPlaces: Int = 0,
        hasRedline: Bool = false,
        redlineStart: Double? = nil,
        caption: String? = nil,
        scaleFactor: CGFloat? = nil
    ) {
        self.title = title
        self.unitText = unit
        self.hasRedline = hasRedline
        self.scaleFactor = scaleFactor
        
        let range = maxValue - minValue
        if let redlineStart, range > 0 {
            self.redlineStartRatio = min(max((redlineStart - minValue) / range, 0.0), 1.0)
        } else {
            self.redlineStartRatio = 0.92
        }
        
        guard let value else {
            self.valueText = "—"
            self.fraction = 0.0
            self.status = .stale
            self.caption = caption
            return
        }
        
        if decimalPlaces > 0 {
            self.valueText = String(format: "%.\(decimalPlaces)f", value)
        } else {
            self.valueText = "\(Int(value.rounded()))"
        }
        
        let clampedVal = min(max(value, minValue), maxValue)
        self.fraction = range > 0 ? (clampedVal - minValue) / range : 0.0
        
        let computedStatus: Status
        if isWarningBelow {
            if let crit = criticalThreshold, value <= crit {
                computedStatus = .critical
            } else if let warn = warningThreshold, value <= warn {
                computedStatus = .warning
            } else {
                computedStatus = .normal
            }
        } else {
            if let crit = criticalThreshold, value >= crit {
                computedStatus = .critical
            } else if let warn = warningThreshold, value >= warn {
                computedStatus = .warning
            } else {
                computedStatus = .normal
            }
        }
        self.status = computedStatus
        
        if let caption {
            self.caption = caption
        } else {
            switch computedStatus {
            case .critical:
                self.caption = isWarningBelow ? "LOW" : "CRITICAL"
            case .warning:
                self.caption = isWarningBelow ? "LOW" : "HOT"
            case .normal, .stale:
                self.caption = nil
            }
        }
    }
    
    private var statusColor: Color {
        switch status {
        case .normal: return AutopalTokens.gaugeNormal
        case .warning: return AutopalTokens.gaugeWarning
        case .critical: return AutopalTokens.gaugeCritical
        case .stale: return AutopalTokens.inkStale
        }
    }
    
    private var textColor: Color {
        switch status {
        case .normal: return AutopalTokens.ink
        case .warning: return AutopalTokens.warning
        case .critical: return AutopalTokens.critical
        case .stale: return AutopalTokens.inkStale
        }
    }
    
    public var body: some View {
        let scale = effectiveScale
        let arcWidth: CGFloat = 120 * scale
        let arcHeight: CGFloat = 104 * scale
        let strokeWidth: CGFloat = max(8, 10 * scale)
        let valueFontSize: CGFloat = 30 * scale
        
        VStack(spacing: AutopalTokens.Spacing.s2) {
            // Gauge Arc Area
            ZStack {
                // Background Track Arc
                GaugeArcShape(fraction: 1.0)
                    .stroke(
                        AutopalTokens.gaugeTrack,
                        style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                    )
                
                // Redline Band (from 92% of redline if enabled)
                if hasRedline {
                    GaugeArcShape(fraction: 1.0, startRatio: redlineStartRatio)
                        .stroke(
                            AutopalTokens.redlineBand,
                            style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                        )
                }
                
                // Active Value Arc
                GaugeArcShape(fraction: fraction)
                    .stroke(
                        statusColor,
                        style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                    )
                    .animation(reduceMotion ? nil : AutopalMotion.medium, value: fraction)
                    .animation(AutopalMotion.fast, value: status)
                
                // Value and Unit inside arc (no numeric rolling transition per §4a)
                VStack(spacing: 0) {
                    Text(valueText)
                        .font(AutopalFont.number(valueFontSize))
                        .foregroundStyle(textColor)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                    
                    Text(unitText)
                        .font(.caption.bold())
                        .foregroundStyle(AutopalTokens.inkMuted)
                }
                .offset(y: 4 * scale)
            }
            .frame(width: arcWidth, height: arcHeight)
            .scaleEffect(pulseScale)

            // Title and status word under the ring (design: "Coolant" / "Warming up"), same as Android Gauge
            VStack(spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(AutopalTokens.ink)
                    .lineLimit(1)
                // Always reserve the status line so tiles in the grid stay the same height.
                Text(caption ?? " ")
                    .font(.footnote)
                    .foregroundStyle(status == .normal || status == .stale ? AutopalTokens.inkMuted : statusColor)
                    .lineLimit(1)
                    .animation(AutopalMotion.fast, value: status)
                    .accessibilityHidden(caption == nil)
            }
        }
        .padding(scale < 0.9 ? AutopalTokens.Spacing.s2 : AutopalTokens.Spacing.s3)
        .frame(maxWidth: .infinity)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: AutopalTokens.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: AutopalTokens.Radius.md, style: .continuous)
                .strokeBorder(
                    status == .critical ? AutopalTokens.critical : (status == .warning ? AutopalTokens.warning : Color.clear),
                    lineWidth: status == .critical || status == .warning ? 2.0 : 0
                )
                .animation(AutopalMotion.fast, value: status)
        )
        .onChange(of: status) { oldVal, newVal in
            guard !reduceMotion else { return }
            // Trigger single ring pulse (1.00 -> 1.03 -> 1.00, 0.3s total) when entering warning or critical (§4a)
            if (newVal == .warning || newVal == .critical) && oldVal == .normal {
                withAnimation(.easeInOut(duration: 0.15)) {
                    pulseScale = 1.03
                }
                withAnimation(.easeInOut(duration: 0.15).delay(0.15)) {
                    pulseScale = 1.0
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(valueText) \(unitText), \(statusAccessibilityDescription)")
    }
    
    private var statusAccessibilityDescription: String {
        switch status {
        case .normal: return "normal"
        case .warning:
            if let caption { return "warning, \(caption.lowercased())" }
            return "warning, attention required"
        case .critical:
            if let caption { return "critical, \(caption.lowercased())" }
            return "critical alert"
        case .stale: return "stale data"
        }
    }
}
