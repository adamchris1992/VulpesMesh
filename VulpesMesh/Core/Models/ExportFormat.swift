import Foundation
import UniformTypeIdentifiers

/// Supported 3D mesh & point-cloud export formats.
public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case usdz
    case obj
    case ply
    case stl

    public var id: String { rawValue }

    public var fileExtension: String { rawValue }

    public var displayName: String {
        switch self {
        case .usdz: return "USDZ (Apple AR / PBR)"
        case .obj: return "OBJ (Wavefront + MTL)"
        case .ply: return "PLY (Stanford Polygon)"
        case .stl: return "STL (3D Printing)"
        }
    }

    public var subtitle: String {
        switch self {
        case .usdz: return "Best for iOS Quick Look, RealityKit, and macOS"
        case .obj: return "Universal mesh with UV coordinates & material file"
        case .ply: return "Preserves vertex colors & point cloud attributes"
        case .stl: return "Watertight-ready triangles for slicers & CAD"
        }
    }

    public var supportsTextures: Bool {
        switch self {
        case .usdz, .obj: return true
        case .ply, .stl: return false
        }
    }

    public var utType: UTType {
        switch self {
        case .usdz: return .usdz
        case .obj: return UTType(filenameExtension: "obj") ?? .data
        case .ply: return UTType(filenameExtension: "ply") ?? .data
        case .stl: return UTType(filenameExtension: "stl") ?? .data
        }
    }
}

/// Physical unit scaling applied during mesh export (internal storage is meters).
public enum ExportUnit: String, CaseIterable, Identifiable, Sendable {
    case meters
    case centimeters
    case millimeters
    case inches

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .meters: return "Meters (m)"
        case .centimeters: return "Centimeters (cm)"
        case .millimeters: return "Millimeters (mm)"
        case .inches: return "Inches (in)"
        }
    }

    /// Multiplier from internal meters to target unit.
    public var scaleFromMeters: Float {
        switch self {
        case .meters: return 1.0
        case .centimeters: return 100.0
        case .millimeters: return 1000.0
        case .inches: return 39.370079
        }
    }
}

/// Coordinate system up-axis convention for exported meshes.
public enum UpAxis: String, CaseIterable, Identifiable, Sendable {
    case yUp
    case zUp

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .yUp: return "Y-Up (RealityKit, Unity, Maya)"
        case .zUp: return "Z-Up (Blender, CAD, Slicers)"
        }
    }
}

/// Configuration bundle for exporting a scan.
public struct ExportOptions: Equatable, Sendable {
    public var format: ExportFormat
    public var unit: ExportUnit
    public var upAxis: UpAxis
    public var applyUserTransform: Bool

    public init(
        format: ExportFormat = .usdz,
        unit: ExportUnit = .meters,
        upAxis: UpAxis = .yUp,
        applyUserTransform: Bool = true
    ) {
        self.format = format
        self.unit = unit
        self.upAxis = upAxis
        self.applyUserTransform = applyUserTransform
    }
}
