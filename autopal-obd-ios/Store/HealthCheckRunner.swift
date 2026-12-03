import Foundation
import Observation
import AutopalCore

public enum HealthCheckState: Equatable {
    case idle
    case running(progress: Double)
    case done(result: HealthCheckResult, finishedAt: Date, wasDemo: Bool, duration: TimeInterval)
    case unavailable(Reason)

    public enum Reason: Equatable { case notConnected, vehicleMoving, cancelled }
}

/// Runs the shared health check (AutopalCore `HealthCheck`) on samples of `VehicleStore` taken every second
/// for `HealthCheck.sampleWindowMs`. Process-wide (AppModel), so CarPlay and the phone see the same run.
/// Same behaviour as Android `HealthCheckRunner.kt` (docs/PARITY.md).
@Observable
@MainActor
public final class HealthCheckRunner {
    public private(set) var state: HealthCheckState = .idle

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let store: VehicleStore
    @ObservationIgnored private let isDemo: @MainActor () -> Bool

    public init(store: VehicleStore, isDemo: @escaping @MainActor () -> Bool) {
        self.store = store
        self.isDemo = isDemo
    }

    /// Returns false (and sets `.unavailable`) when a check cannot start: not live, or the car is moving.
    @discardableResult
    public func start() -> Bool {
        if case .running = state { return true }
        guard store.phase == .live else { state = .unavailable(.notConnected); return false }
        guard (store.speed ?? 0) <= 0 else { state = .unavailable(.vehicleMoving); return false }

        let demo = isDemo()
        let startedAt = Date()
        state = .running(progress: 0)
        task = Task { [weak self] in
            let steps = Int(HealthCheck.sampleWindowMs / HealthCheck.sampleIntervalMs)
            var samples: [VehicleSnapshot] = []
            for i in 1...steps {
                guard let self, !Task.isCancelled else { return }
                samples.append(self.currentSnapshot())
                self.state = .running(progress: Double(i) / Double(steps))
                try? await Task.sleep(nanoseconds: UInt64(HealthCheck.sampleIntervalMs) * 1_000_000)
            }
            guard let self, !Task.isCancelled else { return }
            let now = Date()
            self.state = .done(result: HealthCheck.evaluate(samples), finishedAt: now, wasDemo: demo,
                               duration: now.timeIntervalSince(startedAt))
        }
        return true
    }

    public func cancel() {
        task?.cancel()
        task = nil
        state = .unavailable(.cancelled)
    }

    /// Stops any run and forgets the last result (e.g. the Demo scenario changed).
    public func reset() {
        task?.cancel()
        task = nil
        state = .idle
    }

    /// Evaluates the current snapshot immediately for `#Preview` result states.
    public func evaluatePreviewNow(wasDemo: Bool = false) {
        let result = HealthCheck.evaluate([currentSnapshot()])
        state = .done(result: result, finishedAt: Date().addingTimeInterval(-120), wasDemo: wasDemo, duration: 58)
    }

    private func currentSnapshot() -> VehicleSnapshot {
        VehicleSnapshot(
            phase: store.phase,
            adapterVersion: store.elmVersion,
            protocolId: store.protocolName,
            vin: store.vin,
            readings: store.readings,
            readiness: store.readiness,
            storedDtcs: store.storedDtcs,
            pendingDtcs: store.pendingDtcs,
            capabilities: store.capabilities,
            slots: store.slots,
            notReported: store.notReported,
            values: store.values,
            permanentDtcs: store.permanentDtcs,
            freezeFrames: store.freezeFrames,
            codeHistory: store.codeHistory,
            misfire: store.misfire,
            ignitionOn: store.ignitionOn
        )
    }
}
