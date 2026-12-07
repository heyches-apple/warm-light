@preconcurrency import AVFoundation
import ScreenLightCore
import SwiftUI
import UIKit

/// Live preview layer for the one capture session. Registers itself with the capture service
/// so tap points convert to device points, and keeps preview/capture rotation current.
struct CameraPreview: UIViewRepresentable {
    let service: CaptureService
    let mirrored: Bool

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = service.session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onOrientation = { [weak service] o in service?.setInterfaceOrientation(o) }
        service.previewLayer = view.previewLayer
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        service.previewLayer = view.previewLayer
        service.previewMirrored = mirrored
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    // swiftlint:disable:next force_cast
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var onOrientation: ((UIInterfaceOrientation) -> Void)?
    private var geometryObservation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateRotation()
    }

    /// A direct 180° landscape turn keeps the bounds, so layout alone may not run: also follow
    /// the scene's effective geometry (iOS 16, key-value observable).
    override func didMoveToWindow() {
        super.didMoveToWindow()
        geometryObservation = window?.windowScene?.observe(\.effectiveGeometry, options: [.new]) { @Sendable [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.updateRotation() } }
        }
        updateRotation()
    }

    private func updateRotation() {
        let o = window?.windowScene?.interfaceOrientation ?? .portrait
        if let c = previewLayer.connection { CaptureRotation(o).apply(to: c) }
        onOrientation?(o)
    }
}

/// Frozen frame with native pinch-to-magnify and panning (UIScrollView), so a hard-to-see
/// object can be examined comfortably after the camera is moved away (ACCEPTANCE I09).
struct FrozenImageView: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomImageView { ZoomImageView() }

    func updateUIView(_ view: ZoomImageView, context: Context) { view.show(image) }
}

final class ZoomImageView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 8
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        backgroundColor = .black
        contentInsetAdjustmentBehavior = .never
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
        isAccessibilityElement = true
        accessibilityLabel = "Frozen frame"
        accessibilityHint = "Pinch to magnify. Use Back to live to return to the camera."
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ image: UIImage) {
        guard imageView.image !== image else { return }
        imageView.image = image
        zoomScale = 1
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if zoomScale == 1 {
            imageView.frame = bounds
            contentSize = bounds.size
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
}

/// Thirds grid and a centre crosshair, for lining up labels and codes.
struct GridOverlay: View {
    @Environment(\.safePalette) private var palette

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Path { p in
                for f in [1.0 / 3, 2.0 / 3] {
                    p.move(to: CGPoint(x: w * f, y: 0)); p.addLine(to: CGPoint(x: w * f, y: h))
                    p.move(to: CGPoint(x: 0, y: h * f)); p.addLine(to: CGPoint(x: w, y: h * f))
                }
                p.move(to: CGPoint(x: w / 2 - 14, y: h / 2)); p.addLine(to: CGPoint(x: w / 2 + 14, y: h / 2))
                p.move(to: CGPoint(x: w / 2, y: h / 2 - 14)); p.addLine(to: CGPoint(x: w / 2, y: h / 2 + 14))
            }
            .stroke(Color(palette.text).opacity(0.55), lineWidth: 1)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct FocusRing: View {
    @Environment(\.safePalette) private var palette
    let point: Point

    var body: some View {
        GeometryReader { _ in
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(palette.text), lineWidth: 1.5)
                .frame(width: 70, height: 70)
                .position(x: point.x, y: point.y)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Camera settings that do not belong on a gesture (I04): torch, exposure, screen brightness,
/// lock, grid, mirror, sound, quality. All controls are illumination-safe palette controls.
struct InspectionSettingsPanel: View {
    @ObservedObject var tools: ToolController
    let close: () -> Void
    @Environment(\.safePalette) private var palette

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.45).ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityLabel("Close camera settings")
                .accessibilityAddTraits(.isButton)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Camera settings").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button(action: close) {
                            Image(systemName: "xmark").font(.body.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("Close camera settings")
                        .accessibilityIdentifier("inspect.settings.close")
                    }
                    if tools.torchSupported {
                        SafeToggleRow(title: "Torch", isOn: Binding(get: { tools.torchOn }, set: { tools.setTorchOn($0) }),
                                      identifier: "inspect.settings.torch")
                        SafeSliderRow(title: "Torch brightness",
                                      value: Binding(get: { tools.prefs.torchIntensity }, set: { tools.setTorchIntensity($0) }),
                                      range: ToolPreferences.torchIntensityRange, step: 0.01,
                                      format: { "\(Int(($0 * 100).rounded()))%" }, identifier: "inspect.settings.torchLevel")
                    }
                    if exposureRange.upperBound > exposureRange.lowerBound {
                        SafeSliderRow(title: "Exposure",
                                      value: Binding(get: { tools.exposureBias }, set: { tools.setExposureBias($0) }),
                                      range: exposureRange, step: 0.1,
                                      format: { String(format: "%+.1f EV", $0) }, identifier: "inspect.settings.exposure")
                    }
                    SafeSliderRow(title: "Screen brightness",
                                  value: Binding(get: { tools.prefs.previewBrightness }, set: { tools.setPreviewBrightness($0) }),
                                  range: ToolPreferences.previewBrightnessRange, step: 0.01,
                                  format: { "\(Int(($0 * 100).rounded()))%" }, identifier: "inspect.settings.screen")
                    if tools.capabilities.supportsFocusLock || tools.capabilities.supportsExposureLock {
                        SafeToggleRow(title: "Lock focus and exposure", footnote: "Tap the image to unlock and refocus",
                                      isOn: Binding(get: { tools.focusExposureLocked }, set: { tools.setFocusExposureLocked($0) }),
                                      identifier: "inspect.settings.lock")
                    }
                    SafeToggleRow(title: "Grid", isOn: Binding(get: { tools.prefs.showGrid }, set: { tools.setShowGrid($0) }),
                                  identifier: "inspect.settings.grid")
                    SafeToggleRow(title: "Mirror image", footnote: "Shows the image flipped, e.g. when using a mirror",
                                  isOn: Binding(get: { tools.prefs.mirrorPreview }, set: { tools.setMirrorPreview($0) }),
                                  identifier: "inspect.settings.mirror")
                    SafeToggleRow(title: "Record sound with video",
                                  footnote: tools.microphoneAuthorization == .denied
                                      ? "Microphone access is off in Settings" : "Asks for the microphone the first time",
                                  isOn: Binding(get: { tools.prefs.recordAudio }, set: { tools.setRecordAudio($0) }),
                                  identifier: "inspect.settings.audio")
                    if tools.microphoneAuthorization == .denied {
                        SafeButton(title: "Open Settings", systemImage: "gear", identifier: "inspect.settings.micSettings") {
                            SystemActions.openSettings()
                        }
                    }
                    if tools.capabilities.videoQualities.count > 1 {
                        Text("Video quality").font(.callout).foregroundStyle(Color(palette.secondaryText))
                        HStack(spacing: 8) {
                            ForEach(tools.capabilities.videoQualities, id: \.self) { q in
                                let selected = tools.effectiveVideoQuality == q
                                Button { tools.setVideoQuality(q) } label: {
                                    Text(q.label).font(.callout.monospacedDigit()).frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .foregroundStyle(Color(selected ? palette.panel : palette.text))
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color(selected ? palette.controlFill : palette.controlTrack)))
                                .disabled(tools.recording.isActive)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .accessibilityIdentifier("inspect.settings.quality.\(q.rawValue)")
                            }
                        }
                    }
                }
                .padding(18)
            }
            .bounceOnlyWhenScrollable()
            .scrollIndicators(.hidden)
            .frame(maxWidth: 460, maxHeight: 560)
            .fixedSize(horizontal: false, vertical: true)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(palette.panel)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color(palette.panelBorder), lineWidth: 1))
            .padding(.horizontal, 12).padding(.bottom, 8)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, close)
        }
        .foregroundStyle(Color(palette.text))
        .buttonStyle(.plain)
    }

    /// Hardware range, limited to ±3 EV so the slider stays fine-grained.
    private var exposureRange: ClosedRange<Double> {
        max(tools.capabilities.minExposureBias, -3)...min(tools.capabilities.maxExposureBias, 3)
    }
}
