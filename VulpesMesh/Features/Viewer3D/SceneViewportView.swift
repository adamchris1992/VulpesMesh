import ModelIO
import QuickLook
import SceneKit
import SceneKit.ModelIO
import SwiftUI

/// Lighting & shading preset for the 3D mesh viewport.
public enum ViewportShadingMode: String, CaseIterable, Identifiable {
    case textured = "Textured"
    case wireframe = "Wireframe"
    case clay = "Clay"

    public var id: String { rawValue }
}

/// Interactive SceneKit 3D viewport supporting orbit/pan/zoom, wireframe, and clay inspection.
public struct SceneViewportView: UIViewRepresentable {
    public let modelURL: URL
    public let shadingMode: ViewportShadingMode
    public let transform: ScanTransform

    public init(
        modelURL: URL,
        shadingMode: ViewportShadingMode,
        transform: ScanTransform
    ) {
        self.modelURL = modelURL
        self.shadingMode = shadingMode
        self.transform = transform
    }

    public func makeUIView(context: Context) -> SCNView {
        let scnView = SCNView()
        scnView.allowsCameraControl = true
        scnView.autoenablesDefaultLighting = true
        scnView.backgroundColor = UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1.0)
        scnView.antialiasingMode = .multisampling4X
        loadScene(into: scnView)
        return scnView
    }

    public func updateUIView(_ scnView: SCNView, context: Context) {
        if context.coordinator.lastLoadedURL != modelURL {
            loadScene(into: scnView)
            context.coordinator.lastLoadedURL = modelURL
        }
        applyShadingAndTransform(in: scnView)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(lastLoadedURL: modelURL)
    }

    public final class Coordinator {
        var lastLoadedURL: URL?
        init(lastLoadedURL: URL?) {
            self.lastLoadedURL = lastLoadedURL
        }
    }

    private func loadScene(into scnView: SCNView) {
        let asset = MDLAsset(url: modelURL)
        asset.loadTextures()
        let scene = SCNScene(mdlAsset: asset)
        scnView.scene = scene
        applyShadingAndTransform(in: scnView)
    }

    private func applyShadingAndTransform(in scnView: SCNView) {
        guard let root = scnView.scene?.rootNode else { return }

        // Apply user scale & rotation to top-level child nodes
        for child in root.childNodes where child.camera == nil && child.light == nil {
            let s = transform.scaleFactor
            child.scale = SCNVector3(s, s, s)
            child.eulerAngles = SCNVector3(
                transform.rotationEulerDegrees.x * .pi / 180,
                transform.rotationEulerDegrees.y * .pi / 180,
                transform.rotationEulerDegrees.z * .pi / 180
            )
        }

        // Apply shading mode recursively
        root.enumerateChildNodes { node, _ in
            guard let materials = node.geometry?.materials else { return }
            for material in materials {
                switch shadingMode {
                case .textured:
                    material.fillMode = .fill
                case .wireframe:
                    material.fillMode = .lines
                case .clay:
                    material.fillMode = .fill
                    material.diffuse.contents = UIColor(white: 0.78, alpha: 1.0)
                }
            }
        }
    }
}

/// Native iOS Quick Look sheet for AR placement & USDZ inspection.
public struct ARQuickLookView: UIViewControllerRepresentable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    public func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}

    public func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    public final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }

        public func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
