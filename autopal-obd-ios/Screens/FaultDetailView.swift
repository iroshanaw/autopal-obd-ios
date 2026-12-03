import SwiftUI
import AutopalCore

/// Classification of a diagnostic trouble code shown in Faults and FaultDetailView.
public enum FaultKind: String, Sendable, Hashable {
    case stored
    case pending
    case permanent
}

/// Detail screen for a single diagnostic trouble code, including plain-word advice and
/// Mode 02 freeze frame telemetry ("When it was stored", CAPABILITY-MODEL §5).
public struct FaultDetailView: View {
    @Environment(AppModel.self) private var appModel

    public let code: String
    public let kind: FaultKind

    public init(code: String, kind: FaultKind) {
        self.code = code
        self.kind = kind
    }

    private var info: ReadingText.DtcInfo {
        ReadingText.dtcInfo(code)
    }

    private var badgeLabel: String {
        switch kind {
        case .stored:
            return info.critical ? "STOP" : "SOON"
        case .pending:
            return "INFO"
        case .permanent:
            return "PERMANENT"
        }
    }

    private var badgeForeground: Color {
        switch kind {
        case .stored:
            return info.critical ? AutopalTokens.onCritical : AutopalTokens.ink
        case .pending, .permanent:
            return AutopalTokens.inkMuted
        }
    }

    private var badgeBackground: Color {
        switch kind {
        case .stored:
            return info.critical ? AutopalTokens.critical : AutopalTokens.warning
        case .pending, .permanent:
            return AutopalTokens.surfaceHigh
        }
    }

    private var kindNote: String? {
        switch kind {
        case .stored:
            return nil
        case .pending:
            return "This pending code hasn't been confirmed yet and may clear on its own."
        case .permanent:
            return "Permanent codes stay stored until the car finishes its own self-checks after repair."
        }
    }

    private var matchingFreezeFrame: FreezeFrame? {
        let frames = appModel.vehicleStore.freezeFrames
        if let exact = frames.first(where: { $0.dtc?.uppercased() == code.uppercased() }) {
            return exact
        }
        if kind == .stored, appModel.vehicleStore.storedDtcs.first?.uppercased() == code.uppercased() {
            return frames.first(where: { $0.dtc == nil })
        }
        return nil
    }

    private var freezeFrameRows: [(id: String, label: String, value: String)] {
        guard let frame = matchingFreezeFrame else { return [] }
        let fmt = appModel.settingsStore.unitFormatter
        return FreezeFrameDecoder.shown.compactMap { id in
            guard let raw = frame.values[id] else { return nil }
            let label = ReadingRegistry.shared.byId(id)?.label ?? id
            let formatted: String
            switch id {
            case "speed":
                formatted = fmt.formatSpeed(raw)
            case "rpm":
                formatted = fmt.formatRpm(raw)
            case "coolant":
                formatted = fmt.formatTemperature(raw)
            case "load":
                formatted = fmt.formatPercentage(raw)
            case "stft_b1", "ltft_b1":
                formatted = String(format: raw > 0 ? "+%.1f %%" : "%.1f %%", raw)
            default:
                let unit = ReadingRegistry.shared.byId(id)?.unit ?? ""
                formatted = unit.isEmpty ? String(format: "%.1f", raw) : "\(String(format: "%.1f", raw)) \(unit)"
            }
            return (id: id, label: label, value: formatted)
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s4) {
                summaryCard
                freezeFrameCard

                Text("Obdla reads codes but never clears them. Clearing hides problems and resets the emissions monitors.")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            }
            .padding(AutopalTokens.Spacing.s4)
        }
        .background(AutopalTokens.bg)
        .navigationTitle(code)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Cards

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
            HStack(spacing: AutopalTokens.Spacing.s2) {
                Text(code)
                    .font(AutopalFont.rowValue)
                    .foregroundStyle(AutopalTokens.ink)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(AutopalTokens.surfaceHigh)
                    .clipShape(Capsule())

                Text(badgeLabel)
                    .font(.caption.bold())
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(badgeForeground)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(badgeBackground)
                    .clipShape(Capsule())

                Spacer()
            }

            Text(info.name)
                .font(.title2.bold())
                .foregroundStyle(AutopalTokens.ink)

            VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s1) {
                Text("What this means")
                    .font(.subheadline.bold())
                    .foregroundStyle(AutopalTokens.inkMuted)
                Text(info.advice)
                    .font(.body)
                    .foregroundStyle(AutopalTokens.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let kindNote {
                    Text(kindNote)
                        .font(.footnote)
                        .foregroundStyle(AutopalTokens.inkMuted)
                        .padding(.top, 2)
                }
            }
        }
        .padding(AutopalTokens.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var freezeFrameCard: some View {
        let rows = freezeFrameRows
        return VStack(alignment: .leading, spacing: AutopalTokens.Spacing.s3) {
            Text("When it was stored")
                .font(.subheadline.bold())
                .foregroundStyle(AutopalTokens.inkMuted)

            if rows.isEmpty {
                Text("The car didn't store a snapshot for this code.")
                    .font(.footnote)
                    .foregroundStyle(AutopalTokens.inkMuted)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        HStack {
                            Text(row.label)
                                .font(.body)
                                .foregroundStyle(AutopalTokens.ink)
                            Spacer()
                            Text(row.value)
                                .font(AutopalFont.rowValue)
                                .foregroundStyle(AutopalTokens.inkMuted)
                        }
                        .padding(.vertical, AutopalTokens.Spacing.s2)

                        if index < rows.count - 1 {
                            Divider().overlay(AutopalTokens.outline)
                        }
                    }
                }
            }
        }
        .padding(AutopalTokens.Spacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AutopalTokens.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
