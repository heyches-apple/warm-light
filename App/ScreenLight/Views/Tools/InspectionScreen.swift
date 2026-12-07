import ScreenLightCore
import SwiftUI

/// Illuminated inspection (D-16): live rear camera with independent torch, freeze, photo,
/// video and on-demand recognition. Unlike the screen light it keeps the minimum visible
/// controls needed for capture, recording status and a clear way back.
///
/// Gestures on the image (one engine): vertical = torch, horizontal / pinch = zoom,
/// tap = focus (after the double-tap window), double tap = torch on/off, long press = menu.
/// Buttons sit above the gesture surface, so pressing them never adjusts anything else.
struct InspectionScreen: View {
    @ObservedObject var controller: LightController
    @ObservedObject var tools: ToolController
    let services: ToolServices
    @Environment(\.safePalette) private var palette
    @State private var showSettings = false
    @State private var cue = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea().accessibilityHidden(true)
            imageLayer
            if tools.prefs.showGrid { GridOverlay() }
            if let p = tools.focusIndicator, tools.isLive { FocusRing(point: p) }
            // Capture confirmation: a brief *dark* pulse, never a white flash (ACCEPTANCE P04).
            Color.black.opacity(cue ? 0.55 : 0).ignoresSafeArea().allowsHitTesting(false)
                .accessibilityHidden(true)
            chrome
            stateCard
            if tools.recognition != .idle {
                RecognitionPanel(tools: tools, media: services.media)
                    .transition(.opacity)
            }
            if showSettings {
                InspectionSettingsPanel(tools: tools) { showSettings = false }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: tools.indicatorsVisible)
        .animation(.easeOut(duration: 0.2), value: showSettings)
        .onChange(of: tools.captureCount) { _ in
            cue = true
            withAnimation(.easeOut(duration: 0.35)) { cue = false }
            UIAccessibility.post(notification: .announcement, argument: "Photo taken")
        }
    }

    // MARK: Image

    @ViewBuilder private var imageLayer: some View {
        if let frozen = tools.frozen {
            if case let .frozen(id) = frozen, let image = services.media?.image(for: id) {
                FrozenImageView(image: image)
                    .scaleEffect(x: tools.prefs.mirrorPreview ? -1 : 1, y: 1)
                    .ignoresSafeArea()
            } else {
                Text("Freezing…").font(.headline).foregroundStyle(Color(palette.text))
            }
        } else {
            if let capture = services.capture, tools.cameraAuthorization == .authorized {
                CameraPreview(service: capture, mirrored: tools.prefs.mirrorPreview)
                    .scaleEffect(x: tools.prefs.mirrorPreview ? -1 : 1, y: 1)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
            TouchSurface(controller: controller,
                         onPinch: { scale, phase in tools.pinch(scale: scale, phase: phase) })
                .ignoresSafeArea()
                .modifier(InspectionAccessibility(controller: controller, tools: tools))
        }
    }

    // MARK: Chrome

    private var chrome: some View {
        VStack(spacing: 10) {
            topBar
            Spacer(minLength: 0)
            if tools.indicatorsVisible, tools.isLive { meters }
            if !tools.media.isEmpty { MediaStrip(tools: tools, media: services.media) }
            if tools.frozen == nil { liveBar } else { frozenBar }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var topBar: some View {
        HStack {
            ToolButton(systemImage: "lightbulb", label: "Back to screen light", size: 44,
                       identifier: "inspect.screenLight") { controller.returnToScreenLight() }
            Spacer()
            if tools.recording.isActive { RecordingBadge(tools: tools) }
            Spacer()
            ToolButton(systemImage: "slider.horizontal.3", label: "Camera settings", size: 44,
                       identifier: "inspect.settings") { showSettings = true }
        }
    }

    private var meters: some View {
        HStack(alignment: .bottom, spacing: 16) {
            if tools.capabilities.maxZoom > tools.capabilities.minZoom {
                ZoomMeter(zoom: tools.zoom, minZoom: tools.capabilities.minZoom, maxZoom: tools.capabilities.maxZoom)
                    .frame(maxWidth: 260)
            }
            if tools.torchSupported {
                ToolLevelMeter(value: tools.torchOn ? tools.prefs.torchIntensity : 0,
                               label: tools.torchOn ? "\(Int((tools.prefs.torchIntensity * 100).rounded()))%" : "Off")
                    .frame(width: 40, height: 110)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.45)))
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private var liveBar: some View {
        let busy = tools.recording.isActive
        let ready = tools.sessionRunning
        return VStack(spacing: 12) {
            HStack(spacing: 22) {
                if tools.torchSupported {
                    ToolButton(systemImage: tools.torchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                               label: tools.torchOn ? "Turn torch off" : "Turn torch on", size: 46,
                               identifier: "inspect.torch") { tools.toggleTorch() }
                }
                ToolButton(systemImage: "text.viewfinder", label: "Read text", size: 46,
                           disabled: busy || !ready, identifier: "inspect.text") { tools.recognize(.text) }
                ToolButton(systemImage: "qrcode.viewfinder", label: "Scan QR code or barcode", size: 46,
                           disabled: busy || !ready, identifier: "inspect.codes") { tools.recognize(.codes) }
            }
            HStack(spacing: 30) {
                ToolButton(systemImage: "pause.fill", label: "Freeze frame", size: 52,
                           disabled: busy || !ready, identifier: "inspect.freeze") { tools.freeze() }
                ToolButton(systemImage: "camera.fill", label: "Take photo", size: 70, prominent: true,
                           disabled: !ready, identifier: "inspect.shutter") { tools.capturePhoto() }
                ToolButton(systemImage: busy ? "stop.fill" : "record.circle",
                           label: busy ? "Stop recording" : "Record video", size: 52,
                           disabled: !ready && !busy, identifier: "inspect.record") { tools.toggleRecording() }
            }
        }
    }

    private var frozenBar: some View {
        let frozenID: UUID? = { if case let .frozen(id) = tools.frozen { return id }; return nil }()
        let saved = frozenID.map { id in tools.media.contains { $0.id == id } } ?? false
        return HStack(spacing: 18) {
            ToolButton(systemImage: "play.fill", label: "Back to live", size: 52,
                       identifier: "inspect.live") { tools.returnToLive() }
            ToolButton(systemImage: saved ? "checkmark" : "square.and.arrow.down", label: saved ? "Saving" : "Save to Photos",
                       size: 46, disabled: frozenID == nil || saved, identifier: "inspect.saveFrozen") { tools.saveFrozen() }
            ToolButton(systemImage: "square.and.arrow.up", label: "Share frozen frame", size: 46,
                       disabled: frozenID == nil, identifier: "inspect.shareFrozen") {
                if let id = frozenID, let url = services.media?.shareURL(for: id, kind: .photo) { SystemActions.share([url]) }
            }
            ToolButton(systemImage: "text.viewfinder", label: "Read text", size: 46,
                       disabled: frozenID == nil, identifier: "inspect.text") { tools.recognize(.text) }
            ToolButton(systemImage: "qrcode.viewfinder", label: "Scan QR code or barcode", size: 46,
                       disabled: frozenID == nil, identifier: "inspect.codes") { tools.recognize(.codes) }
        }
    }

    // MARK: In-place states

    @ViewBuilder private var stateCard: some View {
        if tools.frozen == nil {
            if tools.cameraAuthorization == .denied {
                ToolCard {
                    Text("Camera access is off").font(.headline)
                    Text("Allow camera access in Settings to inspect. The torch and the screen light work without it.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    SafeButton(title: "Open Settings", systemImage: "gear", prominent: true,
                               identifier: "inspect.openSettings") { SystemActions.openSettings() }
                    if tools.torchSupported {
                        SafeButton(title: "Use the torch only", systemImage: "flashlight.on.fill",
                                   identifier: "inspect.torchOnly") { controller.enterTorch() }
                    }
                }
            } else if let message = tools.sessionError {
                ToolCard {
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    SafeButton(title: "Try again", systemImage: "arrow.clockwise", prominent: true,
                               identifier: "inspect.retry") { tools.resumeSession() }
                }
            } else if let reason = tools.interruption, reason != .background {
                ToolCard {
                    Text(interruptionText(reason)).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                .allowsHitTesting(false)
            } else if !tools.sessionRequested, tools.cameraAuthorization == .authorized {
                ToolCard {
                    Text("Camera paused").font(.headline)
                    Text("The camera and torch stop when you leave the app. Nothing restarts by itself.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    SafeButton(title: "Resume camera", systemImage: "camera", prominent: true,
                               identifier: "inspect.resume") { tools.resumeSession() }
                }
            }
        }
    }

    private func interruptionText(_ r: CameraInterruption) -> String {
        switch r {
        case .inUseByAnotherApp: return "Another app is using the camera."
        case .audioInUse: return "The microphone is in use by another app, such as a call."
        case .multitasking: return "The camera isn't available while several apps are on screen."
        case .systemPressure: return "The camera paused to let the device cool down."
        case .background, .other: return "The camera is temporarily unavailable."
        }
    }
}

/// VoiceOver / Switch Control equivalents for the image gestures (ACCEPTANCE S10).
struct InspectionAccessibility: ViewModifier {
    @ObservedObject var controller: LightController
    @ObservedObject var tools: ToolController

    func body(content: Content) -> some View {
        content
            .accessibilityElement()
            .accessibilityLabel("Camera view")
            .accessibilityIdentifier("inspectSurface")
            .accessibilityValue(value)
            .accessibilityHint("Swipe up or down to change torch brightness. Actions zoom, focus, freeze or open the menu.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: tools.accessibilityAdjustTorch(steps: 1)
                case .decrement: tools.accessibilityAdjustTorch(steps: -1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Zoom in") { tools.setZoom(tools.zoom * 1.5) }
            .accessibilityAction(named: "Zoom out") { tools.setZoom(tools.zoom / 1.5) }
            .accessibilityAction(named: tools.torchOn ? "Turn torch off" : "Turn torch on") { tools.toggleTorch() }
            .accessibilityAction(named: "Freeze frame") { tools.freeze() }
            .accessibilityAction(named: "Back to screen light") { controller.returnToScreenLight() }
            .accessibilityAction(named: "Open menu") { controller.openMenu() }
    }

    private var value: String {
        var parts = [String(format: "Zoom %.1f times", tools.zoom)]
        parts.append(tools.torchOn ? "torch \(Int((tools.prefs.torchIntensity * 100).rounded())) percent" : "torch off")
        if tools.focusExposureLocked { parts.append("focus locked") }
        return parts.joined(separator: ", ")
    }
}

struct RecordingBadge: View {
    @ObservedObject var tools: ToolController
    @Environment(\.safePalette) private var palette

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let elapsed = tools.recordingElapsed ?? 0
            HStack(spacing: 6) {
                Image(systemName: "record.circle.fill")
                Text(tools.recording == .idle ? "" : (elapsed > 0 ? LightController.formatRemaining(elapsed) : "Starting…"))
                    .font(.callout.monospacedDigit().weight(.semibold))
                if case .finishing = tools.recording { Text("Saving…").font(.caption) }
            }
            .foregroundStyle(Color(palette.text))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.black.opacity(0.6)))
            .overlay(Capsule().stroke(Color(palette.text), lineWidth: 1.5))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Recording, \(Int(elapsed)) seconds")
            .accessibilityIdentifier("inspect.recordingBadge")
        }
    }
}

/// Unsaved media, each with explicit Retry / Share / Discard (never dropped silently).
struct MediaStrip: View {
    @ObservedObject var tools: ToolController
    let media: MediaStore?
    @Environment(\.safePalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(tools.media) { item in
                HStack(spacing: 10) {
                    Image(systemName: item.kind == .photo ? "photo" : "video")
                    Text(statusText(item)).font(.caption).lineLimit(2)
                    Spacer(minLength: 4)
                    if case .failed = item.state {
                        smallButton("Retry", id: "media.retry") { tools.retrySave(id: item.id) }
                        smallButton("Share", id: "media.share") {
                            if let url = media?.shareURL(for: item.id, kind: item.kind) { SystemActions.share([url]) }
                        }
                        smallButton("Discard", id: "media.discard") { tools.discardMedia(id: item.id) }
                    }
                }
                .foregroundStyle(Color(palette.text))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.6)))
        .buttonStyle(.plain)
    }

    private func statusText(_ item: MediaItem) -> String {
        switch item.state {
        case .capturing: return "Taking photo…"
        case .saving: return "Saving to Photos…"
        case .saved: return "Saved"
        case let .failed(message): return "Not saved. \(message)"
        }
    }

    private func smallButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).frame(minHeight: 36)
            .background(Capsule().fill(Color(palette.controlTrack)))
            .accessibilityIdentifier(id)
    }
}
