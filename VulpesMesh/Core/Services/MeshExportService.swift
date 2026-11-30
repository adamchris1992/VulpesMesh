import Foundation
import ModelIO
import SceneKit
import SceneKit.ModelIO
import simd

public enum MeshExportError: LocalizedError {
    case fileNotFound(URL)
    case unsupportedFormat(String)
    case emptyAsset
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return "Source model file not found at \(url.lastPathComponent)."
        case .unsupportedFormat(let ext):
            return "Export format .\(ext) is not supported by ModelIO on this device."
        case .emptyAsset:
            return "The 3D asset contains no exportable mesh geometry."
        case .exportFailed(let reason):
            return "Export failed: \(reason)"
        }
    }
}

/// Inspects, transforms, and exports 3D meshes across USDZ, OBJ, PLY, and STL using ModelIO.
public struct MeshExportService: Sendable {
    public init() {}

    /// Reads an existing 3D model file and computes vertex, triangle, and bounding-box statistics.
    public func inspectMesh(at url: URL) throws -> MeshStats {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MeshExportError.fileNotFound(url)
        }

        let asset = MDLAsset(url: url)
        asset.loadTextures()

        var totalVertices = 0
        var totalTriangles = 0
        var hasTextures = false

        let childMeshes = collectMeshes(from: asset)
        for mesh in childMeshes {
            totalVertices += mesh.vertexCount
            let submeshes = (mesh.submeshes as? [MDLSubmesh]) ?? []
            for submesh in submeshes {
                switch submesh.geometryType {
                case .triangles:
                    totalTriangles += submesh.indexCount / 3
                case .triangleStrips:
                    totalTriangles += max(0, submesh.indexCount - 2)
                case .quads:
                    totalTriangles += (submesh.indexCount / 4) * 2
                default:
                    totalTriangles += submesh.indexCount / 3
                }
                if submesh.material != nil {
                    hasTextures = true
                }
            }
        }

        let bounds = asset.boundingBox
        let extent = bounds.maxBounds - bounds.minBounds
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        return MeshStats(
            vertexCount: totalVertices,
            triangleCount: totalTriangles,
            boundingBoxMeters: Vec3(extent),
            fileSizeBytes: fileSize,
            hasTextures: hasTextures,
            hasClassifications: false
        )
    }

    /// Exports a source 3D model to the requested format, unit scale, and up-axis.
    public func export(
        sourceURL: URL,
        to destinationURL: URL,
        options: ExportOptions,
        transform: ScanTransform = ScanTransform()
    ) throws -> URL {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw MeshExportError.fileNotFound(sourceURL)
        }

        let ext = options.format.fileExtension
        guard MDLAsset.canExportFileExtension(ext) else {
            throw MeshExportError.unsupportedFormat(ext)
        }

        let asset = MDLAsset(url: sourceURL)
        asset.loadTextures()

        let meshes = collectMeshes(from: asset)
        guard !meshes.isEmpty else {
            throw MeshExportError.emptyAsset
        }

        let compositeMatrix = buildTransformMatrix(options: options, transform: transform)
        if compositeMatrix != matrix_identity_float4x4 {
            for i in 0..<asset.count {
                let obj = asset.object(at: i)
                let existing = obj.transform?.matrix ?? matrix_identity_float4x4
                obj.transform = MDLTransform(matrix: simd_mul(compositeMatrix, existing))
            }
        }

        let parentDir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        do {
            try asset.export(to: destinationURL)
        } catch {
            throw MeshExportError.exportFailed(error.localizedDescription)
        }

        return destinationURL
    }

    /// Preferred on-disk extension for primary scan models (USDZ when ModelIO can write it).
    public static var preferredModelExtension: String {
        if MDLAsset.canExportFileExtension("usdz") { return "usdz" }
        if MDLAsset.canExportFileExtension("usdc") { return "usdc" }
        return "obj"
    }

    /// Generates a procedural calibration mesh (faceted sphere) for Simulator & tests.
    public func createSampleMesh(at destinationURL: URL) throws -> MeshStats {
        let allocator = MDLMeshBufferDataAllocator()
        let sphere = MDLMesh(
            sphereWithExtent: SIMD3<Float>(0.5, 0.5, 0.5),
            segments: SIMD2<UInt32>(24, 24),
            inwardNormals: false,
            geometryType: .triangles,
            allocator: allocator
        )
        sphere.name = "VulpesCalibrationCore"

        let material = MDLMaterial(name: "FoxAmber", scatteringFunction: MDLPhysicallyPlausibleScatteringFunction())
        let baseColorProp = MDLMaterialProperty(
            name: "baseColor",
            semantic: .baseColor,
            float3: SIMD3<Float>(0.945, 0.431, 0.145)
        )
        let roughnessProp = MDLMaterialProperty(name: "roughness", semantic: .roughness, float: 0.35)
        let metallicProp = MDLMaterialProperty(name: "metallic", semantic: .metallic, float: 0.15)
        material.setProperty(baseColorProp)
        material.setProperty(roughnessProp)
        material.setProperty(metallicProp)

        let submeshes = (sphere.submeshes as? [MDLSubmesh]) ?? []
        for submesh in submeshes {
            submesh.material = material
        }

        let asset = MDLAsset(bufferAllocator: allocator)
        asset.add(sphere)

        let parentDir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        try asset.export(to: destinationURL)
        return try inspectMesh(at: destinationURL)
    }

    // MARK: - Helpers

    private func collectMeshes(from asset: MDLAsset) -> [MDLMesh] {
        var result: [MDLMesh] = []
        for i in 0..<asset.count {
            collectMeshes(in: asset.object(at: i), into: &result)
        }
        return result
    }

    private func collectMeshes(in object: MDLObject, into result: inout [MDLMesh]) {
        if let mesh = object as? MDLMesh {
            result.append(mesh)
        }
        for child in object.children.objects {
            collectMeshes(in: child, into: &result)
        }
    }

    private func buildTransformMatrix(options: ExportOptions, transform: ScanTransform) -> simd_float4x4 {
        var matrix = matrix_identity_float4x4

        // Unit conversion scale
        let unitScale = options.unit.scaleFromMeters
        let userScale = options.applyUserTransform ? transform.scaleFactor : 1.0
        let totalScale = unitScale * userScale
        if totalScale != 1.0 {
            let scaleMat = simd_float4x4(diagonal: SIMD4<Float>(totalScale, totalScale, totalScale, 1.0))
            matrix = simd_mul(scaleMat, matrix)
        }

        // User rotation (degrees -> radians) and translation
        if options.applyUserTransform {
            let rx = transform.rotationEulerDegrees.x * .pi / 180
            let ry = transform.rotationEulerDegrees.y * .pi / 180
            let rz = transform.rotationEulerDegrees.z * .pi / 180
            let rot = simd_float4x4(
                simd_quatf(angle: rz, axis: SIMD3<Float>(0, 0, 1)) *
                simd_quatf(angle: ry, axis: SIMD3<Float>(0, 1, 0)) *
                simd_quatf(angle: rx, axis: SIMD3<Float>(1, 0, 0))
            )
            matrix = simd_mul(rot, matrix)

            var trans = matrix_identity_float4x4
            trans.columns.3 = SIMD4<Float>(
                transform.offsetMeters.x * unitScale,
                transform.offsetMeters.y * unitScale,
                transform.offsetMeters.z * unitScale,
                1.0
            )
            matrix = simd_mul(trans, matrix)
        }

        // Y-Up -> Z-Up (+90 deg around X)
        if options.upAxis == .zUp {
            let zUpRot = simd_float4x4(simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0)))
            matrix = simd_mul(zUpRot, matrix)
        }

        return matrix
    }
}
