import ARKit
import Foundation
import ModelIO
import RealityKit
import simd

/// Manages ARKit LiDAR SceneReconstruction and bakes ARMeshAnchors into exportable MDLAssets.
@MainActor
public final class LiDARSessionManager: NSObject, ObservableObject, ARSessionDelegate {
    @Published public private(set) var isScanning = false
    @Published public private(set) var anchorCount = 0
    @Published public private(set) var triangleCount = 0
    @Published public private(set) var vertexCount = 0
    @Published public private(set) var statusMessage = "Ready to scan room"
    @Published public var showMeshOverlay = true

    private var anchors: [UUID: ARMeshAnchor] = [:]
    public weak var arView: ARView?

    public override init() {
        super.init()
    }

    public func prepareCameraPreview(in arView: ARView) {
        self.arView = arView
        #if targetEnvironment(simulator)
        statusMessage = "LiDAR SceneReconstruction requires a physical LiDAR device."
        isScanning = false
        #else
        arView.session.delegate = self
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        isScanning = false
        statusMessage = "Tap Start Scanning when ready"
        #endif
    }

    public func startScanning() {
        #if targetEnvironment(simulator)
        statusMessage = "LiDAR SceneReconstruction requires a physical LiDAR device."
        isScanning = false
        #else
        guard let arView else { return }
        arView.session.delegate = self
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) ||
              ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) else {
            statusMessage = "LiDAR scanner is not available on this device."
            isScanning = false
            return
        }

        let config = ARWorldTrackingConfiguration()
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
            config.sceneReconstruction = .meshWithClassification
        } else {
            config.sceneReconstruction = .mesh
        }
        config.environmentTexturing = .automatic
        config.planeDetection = [.horizontal, .vertical]

        if showMeshOverlay {
            arView.debugOptions.insert(.showSceneUnderstanding)
        }
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        anchors.removeAll()
        anchorCount = 0
        triangleCount = 0
        vertexCount = 0
        isScanning = true
        statusMessage = "Sweep slowly across walls, floors, and furniture"
        #endif
    }

    public func toggleOverlay() {
        showMeshOverlay.toggle()
        #if !targetEnvironment(simulator)
        guard let arView else { return }
        if showMeshOverlay {
            arView.debugOptions.insert(.showSceneUnderstanding)
        } else {
            arView.debugOptions.remove(.showSceneUnderstanding)
        }
        #endif
    }

    public func stopScanning() {
        #if !targetEnvironment(simulator)
        arView?.session.pause()
        #endif
        isScanning = false
        statusMessage = "Scan paused"
    }

    /// Merges all captured ARMeshAnchors into a single unified USDZ/OBJ mesh off the main thread.
    public func saveCapturedMesh(to outputURL: URL) async throws -> MeshStats {
        let capturedAnchors = Array(anchors.values)
        guard !capturedAnchors.isEmpty else {
            throw MeshExportError.emptyAsset
        }

        let hasClassifications = ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)

        return try await Task.detached(priority: .userInitiated) {
            var mergedVertices = [SIMD3<Float>]()
            var mergedIndices = [UInt32]()

            var totalVerts = 0
            var totalIndices = 0
            for anchor in capturedAnchors {
                totalVerts += anchor.geometry.vertices.count
                totalIndices += anchor.geometry.faces.count * anchor.geometry.faces.indexCountPerPrimitive
            }
            mergedVertices.reserveCapacity(totalVerts)
            mergedIndices.reserveCapacity(totalIndices)

            var minBound = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
            var maxBound = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)

            for anchor in capturedAnchors {
                let geometry = anchor.geometry
                let vertCount = geometry.vertices.count
                let faceCount = geometry.faces.count
                guard vertCount > 0, faceCount > 0 else { continue }

                let baseVertexIndex = UInt32(mergedVertices.count)
                let vertStride = geometry.vertices.stride
                let vertOffset = geometry.vertices.offset
                let vertBase = geometry.vertices.buffer.contents()

                for i in 0..<vertCount {
                    let ptr = vertBase.advanced(by: vertOffset + i * vertStride)
                    let local = ptr.assumingMemoryBound(to: SIMD3<Float>.self).pointee
                    let world4 = simd_mul(anchor.transform, SIMD4<Float>(local.x, local.y, local.z, 1.0))
                    let worldPos = SIMD3<Float>(world4.x, world4.y, world4.z)
                    minBound = simd_min(minBound, worldPos)
                    maxBound = simd_max(maxBound, worldPos)
                    mergedVertices.append(worldPos)
                }

                let indexCount = faceCount * geometry.faces.indexCountPerPrimitive
                let indexBase = geometry.faces.buffer.contents()
                if geometry.faces.bytesPerIndex == 2 {
                    let ptr = indexBase.assumingMemoryBound(to: UInt16.self)
                    for i in 0..<indexCount {
                        mergedIndices.append(baseVertexIndex + UInt32(ptr[i]))
                    }
                } else {
                    let ptr = indexBase.assumingMemoryBound(to: UInt32.self)
                    for i in 0..<indexCount {
                        mergedIndices.append(baseVertexIndex + ptr[i])
                    }
                }
            }

            guard !mergedVertices.isEmpty, !mergedIndices.isEmpty else {
                throw MeshExportError.emptyAsset
            }

            let allocator = MDLMeshBufferDataAllocator()
            let asset = MDLAsset(bufferAllocator: allocator)

            let scattering = MDLScatteringFunction()
            let defaultMaterial = MDLMaterial(name: "RoomClay", scatteringFunction: scattering)
            let baseColor = MDLMaterialProperty(
                name: "baseColor",
                semantic: .baseColor,
                color: CGColor(red: 0.82, green: 0.84, blue: 0.88, alpha: 1.0)
            )
            defaultMaterial.setProperty(baseColor)

            let vertexData = mergedVertices.withUnsafeBytes { Data($0) }
            let vertexBuffer = allocator.newBuffer(with: vertexData, type: .vertex)
            let indexData = mergedIndices.withUnsafeBytes { Data($0) }
            let indexBuffer = allocator.newBuffer(with: indexData, type: .index)

            let submesh = MDLSubmesh(
                indexBuffer: indexBuffer,
                indexCount: mergedIndices.count,
                indexType: .uInt32,
                geometryType: .triangles,
                material: defaultMaterial
            )

            let descriptor = MDLVertexDescriptor()
            descriptor.attributes[0] = MDLVertexAttribute(
                name: MDLVertexAttributePosition,
                format: .float3,
                offset: 0,
                bufferIndex: 0
            )
            descriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)

            let mesh = MDLMesh(
                vertexBuffer: vertexBuffer,
                vertexCount: mergedVertices.count,
                descriptor: descriptor,
                submeshes: [submesh]
            )
            mesh.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.5)
            asset.add(mesh)

            let dir = outputURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }

            try asset.export(to: outputURL)

            let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
            let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            let extents = maxBound - minBound

            return MeshStats(
                vertexCount: mergedVertices.count,
                triangleCount: mergedIndices.count / 3,
                fileSizeBytes: fileSize,
                boundingWidthMeters: extents.x,
                boundingHeightMeters: extents.y,
                boundingDepthMeters: extents.z,
                hasTextures: false,
                hasClassifications: hasClassifications
            )
        }.value
    }

    // MARK: - ARSessionDelegate

    nonisolated public func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        let meshAnchors = anchors.compactMap { $0 as? ARMeshAnchor }
        guard !meshAnchors.isEmpty else { return }
        Task { @MainActor in
            for anchor in meshAnchors {
                self.anchors[anchor.identifier] = anchor
            }
            self.recalculateTotals()
        }
    }

    nonisolated public func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        let meshAnchors = anchors.compactMap { $0 as? ARMeshAnchor }
        guard !meshAnchors.isEmpty else { return }
        Task { @MainActor in
            for anchor in meshAnchors {
                self.anchors[anchor.identifier] = anchor
            }
            self.recalculateTotals()
        }
    }

    nonisolated public func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        let ids = anchors.map(\.identifier)
        Task { @MainActor in
            for id in ids {
                self.anchors.removeValue(forKey: id)
            }
            self.recalculateTotals()
        }
    }

    private func recalculateTotals() {
        anchorCount = anchors.count
        var verts = 0
        var tris = 0
        for anchor in anchors.values {
            verts += anchor.geometry.vertices.count
            tris += anchor.geometry.faces.count
        }
        vertexCount = verts
        triangleCount = tris
    }
}
