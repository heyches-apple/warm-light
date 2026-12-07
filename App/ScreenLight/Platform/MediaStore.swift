import ImageIO
import Photos
import ScreenLightCore
import UIKit

/// Live `MediaDriver`. Holds captured media until it is in Apple Photos or explicitly discarded
/// (ACCEPTANCE P06, V08). Photos to save and recordings live as files in
/// Application Support/ScreenLight/PendingMedia so a failed save survives relaunch; freeze and
/// recognition stills stay in memory only. Not a media library: nothing is kept after saving.
@MainActor
final class MediaStore: MediaDriver {
    private var memory: [UUID: Data] = [:]
    /// Freeze/recognition stills (shown while frozen; dropped by `discard` on return to live).
    private var transient: Set<UUID> = []
    private var imageCache: [UUID: UIImage] = [:]
    private let fm = FileManager.default

    nonisolated static var directory: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("ScreenLight/PendingMedia", isDirectory: true)
    }

    nonisolated static func movieURL(for id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).mov") }
    nonisolated static func photoURL(for id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).jpg") }

    func storeStill(id: UUID, data: Data, purpose: StillPurpose) {
        memory[id] = data
        if purpose == .freeze { transient.insert(id) }
        if purpose == .save { try? writePhoto(id: id, data: data) }   // failure: still in memory, save retries
    }

    private func writePhoto(id: UUID, data: Data) throws {
        try fm.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try data.write(to: Self.photoURL(for: id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func image(for id: UUID) -> UIImage? {
        if let cached = imageCache[id] { return cached }
        let data = memory[id] ?? (try? Data(contentsOf: Self.photoURL(for: id)))
        guard let data, let image = UIImage(data: data) else { return nil }
        imageCache[id] = image
        return image
    }

    /// Upright CGImage plus EXIF orientation for Vision.
    func visionImage(for id: UUID) -> (CGImage, CGImagePropertyOrientation)? {
        guard let image = image(for: id), let cg = image.cgImage else { return nil }
        return (cg, CGImagePropertyOrientation(image.imageOrientation))
    }

    /// A file to hand to the share sheet (written on demand for in-memory stills).
    func shareURL(for id: UUID, kind: MediaKind) -> URL? {
        if kind == .video {
            let url = Self.movieURL(for: id)
            return fm.fileExists(atPath: url.path) ? url : nil
        }
        let url = Self.photoURL(for: id)
        if fm.fileExists(atPath: url.path) { return url }
        guard let data = memory[id] else { return nil }
        let tmp = fm.temporaryDirectory.appendingPathComponent("Inspection-\(id.uuidString.prefix(8)).jpg")
        do { try data.write(to: tmp, options: .atomic); return tmp } catch { return nil }
    }

    // MARK: MediaDriver

    func save(id: UUID, kind: MediaKind, completion: @escaping @MainActor (MediaSaveResult) -> Void) {
        let url = kind == .photo ? Self.photoURL(for: id) : Self.movieURL(for: id)
        if kind == .photo, !fm.fileExists(atPath: url.path) {
            guard let data = memory[id] else { completion(.failed("The photo is no longer available.")); return }
            do { try writePhoto(id: id, data: data) } catch {
                completion(.failed("There is not enough storage to keep the photo. Free some space and retry."))
                return
            }
        }
        guard fm.fileExists(atPath: url.path) else { completion(.failed("The file is no longer available.")); return }
        // Add-only access: the app never reads the photo library (ACCEPTANCE P06, S08).
        // @Sendable: Photos calls these on its own queues (see CaptureService.requestCameraAccess).
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { @Sendable status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { MainActor.assumeIsolated { completion(.denied) } }
                return
            }
            PHPhotoLibrary.shared().performChanges({ @Sendable in
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: kind == .photo ? .photo : .video, fileURL: url, options: nil)
            }, completionHandler: { @Sendable ok, error in
                let message = error?.localizedDescription
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { [weak self] in
                        if ok {
                            try? self?.fm.removeItem(at: url)
                            self?.releaseMemory(afterSaving: id)
                            completion(.saved)
                        } else {
                            completion(.failed(message.map { "Couldn't save to Photos: \($0)" } ?? "Couldn't save to Photos."))
                        }
                    }
                }
            })
        }
    }

    /// Saved photos no longer need their bytes in memory; a frozen frame that was saved keeps
    /// its image until the user returns to live (then `discard` releases it).
    private func releaseMemory(afterSaving id: UUID) {
        guard !transient.contains(id) else { return }
        memory[id] = nil
        imageCache[id] = nil
    }

    func discard(id: UUID) {
        transient.remove(id)
        memory[id] = nil
        imageCache[id] = nil
        try? fm.removeItem(at: Self.photoURL(for: id))
        try? fm.removeItem(at: Self.movieURL(for: id))
    }

    func pendingItems() -> [(UUID, MediaKind)] {
        guard let files = try? fm.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap { url in
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
            switch url.pathExtension {
            case "jpg": return (id, .photo)
            case "mov": return (id, .video)
            default: return nil
            }
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
