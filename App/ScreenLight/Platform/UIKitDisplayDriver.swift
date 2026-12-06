import ScreenLightCore
import UIKit

/// Live DisplayDriver. The screen comes from the light surface's window scene (UIScreen.main is
/// deprecated). Only BrightnessSession writes brightness; only LightController toggles idle timer.
@MainActor
final class UIKitDisplayDriver: DisplayDriver {
    weak var screen: UIScreen?

    var brightness: Double {
        guard let screen else { return 0.5 }
        return Double(screen.brightness)
    }

    func setBrightness(_ value: Double) {
        guard let screen else { return }
        let v = CGFloat(value.unitClamped)
        if abs(screen.brightness - v) > 0.0005 { screen.brightness = v }
    }

    func setIdleTimerDisabled(_ disabled: Bool) {
        if UIApplication.shared.isIdleTimerDisabled != disabled {
            UIApplication.shared.isIdleTimerDisabled = disabled
        }
    }
}

/// Rate limiting lives in LightController; this only maps kinds to generators.
@MainActor
final class UIKitHaptics: HapticsDriver {
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private let selection = UISelectionFeedbackGenerator()

    func play(_ kind: HapticKind) {
        switch kind {
        case .limit: rigid.impactOccurred(intensity: 0.7)
        case .landmark: selection.selectionChanged()
        case .toggle: soft.impactOccurred()
        case .lock: rigid.impactOccurred()
        case .selection: soft.impactOccurred(intensity: 0.6)
        }
    }
}

/// One pending wake at a time on the main actor; re-requests for the same deadline are free.
@MainActor
final class MainActorWakeScheduler: WakeScheduler {
    var onWake: (() -> Void)?
    private var task: Task<Void, Never>?
    private var deadline: Double?

    func scheduleWake(atUptime newDeadline: Double?) {
        // Coalesce near-identical requests (e.g. a running timer's deadline recomputed on every
        // 120 Hz touch sample) so the pending wake is not torn down and recreated each frame.
        if newDeadline == deadline { return }
        if let d = deadline, let n = newDeadline, n >= d, n - d < 0.05 { return }
        task?.cancel()
        deadline = newDeadline
        guard let newDeadline else { task = nil; return }
        let delay = max(0, newDeadline - ProcessInfo.processInfo.systemUptime)
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.deadline = nil
            self.onWake?()
        }
    }
}
