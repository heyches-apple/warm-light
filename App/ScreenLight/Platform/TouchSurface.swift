import ScreenLightCore
import SwiftUI
import UIKit

/// Native touch bridge (DECISIONS D-07): raw UITouch samples with their monotonic timestamps go
/// straight to the one GestureEngine via the controller, in every mode (D-16). No SwiftUI
/// gesture recognizers compete. Inspection adds a native pinch recognizer: it cancels the
/// touches it takes over, and a second finger already blocks the engine, so a pinch can never
/// change torch intensity.
struct TouchSurface: UIViewRepresentable {
    let controller: LightController
    var onWindowAvailable: ((UIWindow) -> Void)?
    var onPinch: ((Double, ToolController.PinchPhase) -> Void)?

    func makeUIView(context: Context) -> TouchSurfaceView {
        let view = TouchSurfaceView()
        view.onInput = { [weak controller] input in controller?.handleTouch(input) }
        view.onSizeChange = { [weak controller] in controller?.cancelGesture() }
        view.onWindowAvailable = onWindowAvailable
        view.onPinch = onPinch
        return view
    }

    func updateUIView(_ uiView: TouchSurfaceView, context: Context) {
        uiView.onPinch = onPinch
    }
}

final class TouchSurfaceView: UIView {
    var onInput: ((TouchInput) -> Void)?
    var onSizeChange: (() -> Void)?
    var onWindowAvailable: ((UIWindow) -> Void)?
    var onPinch: ((Double, ToolController.PinchPhase) -> Void)? {
        didSet { pinch.isEnabled = onPinch != nil }
    }
    private lazy var pinch: UIPinchGestureRecognizer = {
        let r = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        r.isEnabled = false
        return r
    }()
    private weak var primary: UITouch?
    private var lastSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        isOpaque = false
        accessibilityIdentifier = "lightSurface"
        addGestureRecognizer(pinch)
    }

    @objc private func handlePinch(_ r: UIPinchGestureRecognizer) {
        switch r.state {
        case .began: onPinch?(Double(r.scale), .began)
        case .changed: onPinch?(Double(r.scale), .changed)
        case .ended, .cancelled, .failed: onPinch?(Double(r.scale), .ended)
        default: break
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { onWindowAvailable?(window) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastSize {
            if lastSize != .zero { onSizeChange?() }   // rotation / resize cancels cleanly
            lastSize = bounds.size
        }
    }

    private func activeCount(_ event: UIEvent?) -> Int {
        event?.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? 1
    }

    private func point(_ touch: UITouch) -> ScreenLightCore.Point {
        let p = touch.location(in: self)
        return ScreenLightCore.Point(Double(p.x), Double(p.y))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let count = activeCount(event)
        if primary == nil, let t = touches.first { primary = t }
        guard let t = primary ?? touches.first else { return }
        onInput?(.began(point(t), time: t.timestamp, touchCount: count,
                        size: ScreenLightCore.Size(Double(bounds.width), Double(bounds.height))))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = primary, touches.contains(t) else {
            if activeCount(event) > 1, let p = primary {
                onInput?(.moved(point(p), time: p.timestamp, touchCount: activeCount(event)))
            }
            return
        }
        let count = activeCount(event)
        // Coalesced samples preserve 120 Hz precision for velocity estimation.
        let samples = event?.coalescedTouches(for: t) ?? [t]
        for s in samples {
            onInput?(.moved(point(s), time: s.timestamp, touchCount: count))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let remaining = max(0, activeCount(event))
        let t = primary.flatMap { touches.contains($0) ? $0 : nil } ?? touches.first!
        onInput?(.ended(point(t), time: t.timestamp, remainingTouches: remaining))
        if remaining == 0 { primary = nil }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        let time = touches.first?.timestamp ?? ProcessInfo.processInfo.systemUptime
        onInput?(.cancelled(time: time))
        if activeCount(event) == 0 { primary = nil }
    }
}
