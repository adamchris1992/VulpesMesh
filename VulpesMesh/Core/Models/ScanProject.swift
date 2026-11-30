import Foundation
import simd

/// Capture pipeline used to acquire a 3D scan.
public enum CaptureMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case objectCapture = "object_capture"
    case lidarRoom = "lidar_room"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .objectCapture: return "Object Capture"
        case .lidarRoom: return "LiDAR Room"
        }
    }

    public var systemImage: String {
        switch self {
        case .objectCapture: return "cube.transparent"
        case .lidarRoom: return "lidar.and.camera"
        }
    }
}

/// Photogrammetry reconstruction detail level.
public enum ReconstructionDetail: String, Codable, CaseIterable, Identifiable, Sendable {
    case preview
    case reduced
    case medium
    case full
    case raw

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .preview: return "Preview (Fast)"
        case .reduced: return "Reduced (Web / AR)"
        case .medium: return "Medium (Balanced)"
        case .full: return "Full (High Detail)"
        case .raw: return "Raw (Max Fidelity)"
        }
    }

    public var subtitle: String {
        switch self {
        case .preview: return "~25k polys · Fastest on-device"
        case .reduced: return "~50k polys · Ideal for Quick Look"
        case .medium: return "~100k polys · 4K PBR textures"
        case .full: return "~250k polys · 8K PBR textures"
        case .raw: return "Uncompressed mesh · Studio export"
        }
    }
}

/// Lifecycle state of a scan project.
public enum ScanStatus: Codable, Equatable, Sendable {
    case capturing
    case reconstructing(progress: Double)
    case completed
    case failed(message: String)

    public var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .capturing: return "Capturing"
        case .reconstructing(let progress):
            return "Processing \(Int((progress * 100).rounded()))%"
        case .completed: return "Ready"
        case .failed: return "Failed"
        }
    }
}

/// Codable 3D vector helper for dimensions, offsets, and bounding boxes.
public struct Vec3: Codable, Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var z: Float

    public init(x: Float = 0, y: Float = 0, z: Float = 0) {
        self.x = x
        self.y = y
        self.z = z
    }

    public init(_ simd: SIMD3<Float>) {
        self.x = simd.x
        self.y = simd.y
        self.z = simd.z
    }

    public var simd: SIMD3<Float> {
        SIMD3<Float>(x, y, z)
    }

    public static let zero = Vec3(x: 0, y: 0, z: 0)
    public static let one = Vec3(x: 1, y: 1, z: 1)
}

/// Geometry & texture statistics extracted from a reconstructed mesh.
public struct MeshStats: Codable, Equatable, Sendable {
    public var vertexCount: Int
    public var triangleCount: Int
    public var boundingBoxMeters: Vec3
    public var fileSizeBytes: Int64
    public var hasTextures: Bool
    public var hasClassifications: Bool

    public init(
        vertexCount: Int = 0,
        triangleCount: Int = 0,
        boundingBoxMeters: Vec3 = .zero,
        fileSizeBytes: Int64 = 0,
        hasTextures: Bool = false,
        hasClassifications: Bool = false
    ) {
        self.vertexCount = vertexCount
        self.triangleCount = triangleCount
        self.boundingBoxMeters = boundingBoxMeters
        self.fileSizeBytes = fileSizeBytes
        self.hasTextures = hasTextures
        self.hasClassifications = hasClassifications
    }

    public var formattedDimensions: String {
        String(
            format: "%.2fm × %.2fm × %.2fm",
            boundingBoxMeters.x,
            boundingBoxMeters.y,
            boundingBoxMeters.z
        )
    }

    public var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }
}

/// Non-destructive user edits applied to a reconstructed mesh in the 3D editor.
public struct ScanTransform: Codable, Equatable, Sendable {
    public var scaleFactor: Float
    public var offsetMeters: Vec3
    public var rotationEulerDegrees: Vec3
    public var cropBoundsMin: Vec3?
    public var cropBoundsMax: Vec3?

    public init(
        scaleFactor: Float = 1.0,
        offsetMeters: Vec3 = .zero,
        rotationEulerDegrees: Vec3 = .zero,
        cropBoundsMin: Vec3? = nil,
        cropBoundsMax: Vec3? = nil
    ) {
        self.scaleFactor = scaleFactor
        self.offsetMeters = offsetMeters
        self.rotationEulerDegrees = rotationEulerDegrees
        self.cropBoundsMin = cropBoundsMin
        self.cropBoundsMax = cropBoundsMax
    }

    public var isIdentity: Bool {
        scaleFactor == 1.0 &&
        offsetMeters == .zero &&
        rotationEulerDegrees == .zero &&
        cropBoundsMin == nil &&
        cropBoundsMax == nil
    }
}

/// Persistent metadata record for a VulpesMesh scan project.
public struct ScanProject: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var mode: CaptureMode
    public var detail: ReconstructionDetail
    public var status: ScanStatus
    public let createdAt: Date
    public var updatedAt: Date
    public var imageCount: Int
    public var modelFileName: String?
    public var thumbnailFileName: String?
    public var stats: MeshStats?
    public var transform: ScanTransform
    public var notes: String

    public init(
        id: UUID = UUID(),
        name: String,
        mode: CaptureMode,
        detail: ReconstructionDetail = .medium,
        status: ScanStatus = .capturing,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        imageCount: Int = 0,
        modelFileName: String? = nil,
        thumbnailFileName: String? = nil,
        stats: MeshStats? = nil,
        transform: ScanTransform = ScanTransform(),
        notes: String = ""
    ) {
        self.id = id
        self.name = name
        self.mode = mode
        self.detail = detail
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.imageCount = imageCount
        self.modelFileName = modelFileName
        self.thumbnailFileName = thumbnailFileName
        self.stats = stats
        self.transform = transform
        self.notes = notes
    }
}
