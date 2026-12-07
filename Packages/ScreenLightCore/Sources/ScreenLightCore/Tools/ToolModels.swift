import Foundation

/// Which experience owns the screen and the touch surface (DECISIONS D-16).
/// Never persisted: every launch starts in `.screenLight` (ACCEPTANCE A01, A07).
public enum AppMode: Equatable, Sendable {
    case screenLight
    /// Rear LED only; the screen is nearly black.
    case torch
    /// Live rear-camera viewfinder with independent torch.
    case inspection
}

/// Recording quality presets. Only those the hardware reports are offered.
public enum VideoQuality: String, Codable, CaseIterable, Sendable {
    case hd720, hd1080, uhd4K

    public var label: String {
        switch self {
        case .hd720: return "720p"
        case .hd1080: return "1080p"
        case .uhd4K: return "4K"
        }
    }
}

/// Persisted preferences of the secondary tools. Nothing here can activate hardware on launch:
/// torch on/off, camera session and recording are never persisted.
public struct ToolPreferences: Equatable, Sendable, Codable {
    /// Requested torch intensity used when the torch is turned on.
    public var torchIntensity: Double = 0.5
    /// Display hardware brightness while inspecting (independent of torch and exposure).
    public var previewBrightness: Double = 0.6
    public var showGrid: Bool = false
    public var mirrorPreview: Bool = false
    /// Record sound with video. Microphone permission is requested only when this is enabled.
    public var recordAudio: Bool = false
    public var videoQuality: VideoQuality = .hd1080

    public static let torchIntensityRange = 0.02...1.0
    public static let previewBrightnessRange = 0.05...1.0

    public init() {}

    public func validated() -> ToolPreferences {
        var p = self
        p.torchIntensity = p.torchIntensity.isFinite
            ? p.torchIntensity.clamped(Self.torchIntensityRange.lowerBound, Self.torchIntensityRange.upperBound) : 0.5
        p.previewBrightness = p.previewBrightness.isFinite
            ? p.previewBrightness.clamped(Self.previewBrightnessRange.lowerBound, Self.previewBrightnessRange.upperBound) : 0.6
        return p
    }

    private enum CodingKeys: String, CodingKey {
        case torchIntensity, previewBrightness, showGrid, mirrorPreview, recordAudio, videoQuality
    }

    /// Lenient: each field falls back independently (same policy as Settings, D-09).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var p = ToolPreferences()
        p.torchIntensity = (try? c.decodeIfPresent(Double.self, forKey: .torchIntensity)) ?? p.torchIntensity
        p.previewBrightness = (try? c.decodeIfPresent(Double.self, forKey: .previewBrightness)) ?? p.previewBrightness
        p.showGrid = (try? c.decodeIfPresent(Bool.self, forKey: .showGrid)) ?? p.showGrid
        p.mirrorPreview = (try? c.decodeIfPresent(Bool.self, forKey: .mirrorPreview)) ?? p.mirrorPreview
        p.recordAudio = (try? c.decodeIfPresent(Bool.self, forKey: .recordAudio)) ?? p.recordAudio
        p.videoQuality = (try? c.decodeIfPresent(VideoQuality.self, forKey: .videoQuality)) ?? p.videoQuality
        self = p.validated()
    }
}

/// What the hardware offers, probed by the driver without requesting any permission.
public struct CameraCapabilities: Equatable, Sendable {
    public var hasRearCamera: Bool
    public var hasTorch: Bool
    public var minZoom: Double
    /// Already capped by `ZoomMapping.policyMaxZoom`.
    public var maxZoom: Double
    public var minExposureBias: Double
    public var maxExposureBias: Double
    public var supportsFocusPoint: Bool
    public var supportsFocusLock: Bool
    public var supportsExposureLock: Bool
    public var videoQualities: [VideoQuality]

    public init(hasRearCamera: Bool, hasTorch: Bool, minZoom: Double = 1, maxZoom: Double = 1,
                minExposureBias: Double = 0, maxExposureBias: Double = 0,
                supportsFocusPoint: Bool = false, supportsFocusLock: Bool = false,
                supportsExposureLock: Bool = false, videoQualities: [VideoQuality] = []) {
        self.hasRearCamera = hasRearCamera
        self.hasTorch = hasTorch
        self.minZoom = minZoom
        self.maxZoom = max(minZoom, maxZoom)
        self.minExposureBias = min(minExposureBias, 0)
        self.maxExposureBias = max(maxExposureBias, 0)
        self.supportsFocusPoint = supportsFocusPoint
        self.supportsFocusLock = supportsFocusLock
        self.supportsExposureLock = supportsExposureLock
        self.videoQualities = videoQualities
    }

    public static let none = CameraCapabilities(hasRearCamera: false, hasTorch: false)
}

public enum Authorization: Equatable, Sendable {
    case notDetermined, authorized, denied
}

/// Coarse thermal level mirrored from ProcessInfo.ThermalState.
public enum ThermalLevel: Int, Comparable, Sendable {
    case nominal, fair, serious, critical
    public static func < (a: ThermalLevel, b: ThermalLevel) -> Bool { a.rawValue < b.rawValue }
}

/// Torch policy (DECISIONS D-17). Pure, so thermal and range rules are testable.
public enum TorchPolicy {
    /// Highest torch level the app will request at a thermal level; nil = torch must be off.
    /// The OS enforces its own limits on top (torch becomes unavailable when too hot).
    public static func maxLevel(thermal: ThermalLevel) -> Double? {
        switch thermal {
        case .nominal, .fair: return 1
        case .serious: return 0.5
        case .critical: return nil
        }
    }

    /// Requested hardware level for an intensity: linear, inside (0, 1], capped by thermal
    /// policy. No perceptual remapping — the LED's real steps are unknown and not simulated.
    public static func hardwareLevel(intensity: Double, thermal: ThermalLevel) -> Double? {
        guard let cap = maxLevel(thermal: thermal) else { return nil }
        let r = ToolPreferences.torchIntensityRange
        return min(intensity.clamped(r.lowerBound, r.upperBound), cap)
    }

    /// The effective hardware level differs visibly from what was requested.
    public static func differsNoticeably(requested: Double, effective: Double) -> Bool {
        abs(requested - effective) > 0.05
    }
}

/// Horizontal swipe ↔ zoom. One full screen width at slow speed spans the whole zoom range on
/// a logarithmic scale, so each step feels like the same magnification change.
public enum ZoomMapping {
    /// Beyond this, digital zoom only magnifies noise for inspection.
    public static let policyMaxZoom = 10.0

    public static func zoom(from current: Double, delta: Double, min lo: Double, max hi: Double) -> Double {
        guard hi > lo, lo > 0, current.isFinite, delta.isFinite else { return current.clamped(lo, max(lo, hi)) }
        let span = log(hi / lo)
        let z = exp(log(current.clamped(lo, hi)) + delta * span)
        return z.clamped(lo, hi)
    }

    /// 0...1 position of a zoom factor on the logarithmic meter.
    public static func fraction(of zoom: Double, min lo: Double, max hi: Double) -> Double {
        guard hi > lo, lo > 0 else { return 0 }
        return (log(zoom.clamped(lo, hi) / lo) / log(hi / lo)).unitClamped
    }
}

/// Why a still is captured. Freeze and recognition stills stay in memory and are never saved
/// unless the user explicitly saves them (ACCEPTANCE I08).
public enum StillPurpose: Equatable, Sendable {
    case save
    case freeze
}

public enum RecordingState: Equatable, Sendable {
    case idle
    case starting(UUID)
    case recording(UUID, startedAt: Double)
    case finishing(UUID)

    public var isActive: Bool { self != .idle }
}

public enum RecordingOutcome: Equatable, Sendable {
    case complete
    /// Stopped by the system (interruption, storage, thermal) with recoverable content.
    case interrupted(String)
    /// Nothing usable was recorded.
    case failed(String)
}

public enum CameraInterruption: Equatable, Sendable {
    case background, inUseByAnotherApp, audioInUse, multitasking, systemPressure, other
}

/// Results reported back by the native drivers (always delivered on the main actor).
public enum CameraEvent: Equatable, Sendable {
    /// Readback of the hardware torch. `effectiveLevel` nil = off.
    case torchChanged(effectiveLevel: Double?, available: Bool)
    case torchFailed(String)
    case sessionRunning(Bool)
    case sessionInterrupted(CameraInterruption)
    case sessionInterruptionEnded
    case sessionFailed(String)
    case stillCaptured(UUID, StillPurpose)
    case stillFailed(UUID, String)
    case recordingStarted(UUID)
    case recordingFinished(UUID, RecordingOutcome)
    case thermalChanged(ThermalLevel)
}

public enum MediaKind: Equatable, Sendable { case photo, video }

/// A captured item on its way to Apple Photos. Items stay listed (with their data kept on disk
/// by the media driver) until saved or explicitly discarded — never silently dropped (P06, V08).
public struct MediaItem: Identifiable, Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case capturing
        case saving
        case saved
        case failed(String)
    }
    public let id: UUID
    public let kind: MediaKind
    public var state: State

    public init(id: UUID, kind: MediaKind, state: State) {
        self.id = id
        self.kind = kind
        self.state = state
    }
}

public enum MediaSaveResult: Equatable, Sendable {
    case saved
    case denied
    case failed(String)
}

public enum FrozenFrame: Equatable, Sendable {
    case capturing(UUID)
    case frozen(UUID)

    public var id: UUID {
        switch self { case let .capturing(id), let .frozen(id): return id }
    }
}

public enum RecognitionKind: Equatable, Sendable { case text, codes }

public enum RecognitionState: Equatable, Sendable {
    case idle
    /// Freezing a frame to analyse (recognition always runs on a frozen frame the user can see).
    case preparing(RecognitionKind)
    case running(RecognitionKind)
    case text(TextRecognitionResult)
    case codes([DecodedCode])
    case failed(RecognitionKind, String)

    public var isBusy: Bool {
        switch self { case .preparing, .running: return true; default: return false }
    }
}

/// Transient, non-blocking message (auto-hides). Persistent conditions such as a denied camera
/// permission are shown in place by the view instead.
public struct ToolNotice: Equatable, Sendable {
    public let text: String
    public init(_ text: String) { self.text = text }
}
