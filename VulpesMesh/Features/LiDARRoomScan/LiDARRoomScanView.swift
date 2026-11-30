import RealityKit
import SwiftUI

/// Live LiDAR room & environment scanning screen using ARKit SceneReconstruction.
public struct LiDARRoomScanView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ProjectStore
    @StateObject private var manager = LiDARSessionManager()

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var savedProject: ScanProject?

    public init(store: ProjectStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                #if !targetEnvironment(simulator)
                LiDARARViewContainer(manager: manager)
                    .ignoresSafeArea()
                #else
                simulatorFallback
                #endif

                VStack {
                    topBar
                    Spacer()
                    telemetryBar
                    controlsBar
                }
                .padding(.vertical, 14)
            }
            .navigationBarHidden(true)
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                manager.stopScanning()
            }
            .alert("Scan Error", isPresented: .constant(errorMessage != nil)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .sheet(item: $savedProject, onDismiss: {
                dismiss()
            }) { project in
                NavigationStack {
                    MeshViewerView(project: project, store: store)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") {
                                    savedProject = nil
                                }
                            }
                        }
                }
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                manager.stopScanning()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.55), in: Circle())
            }

            Spacer()

            Text("LiDAR Room Scan")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.black.opacity(0.55), in: Capsule())

            Spacer()

            Button {
                manager.toggleOverlay()
            } label: {
                Image(systemName: manager.showMeshOverlay ? "eye.fill" : "eye.slash")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.55), in: Circle())
            }
        }
        .padding(.horizontal)
    }

    private var telemetryBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                pill(icon: "square.grid.3x3", text: "\(manager.anchorCount) chunks")
                pill(icon: "triangle", text: "\(manager.triangleCount.formatted()) tris")
                pill(icon: "circle.grid.cross", text: "\(manager.vertexCount.formatted()) verts")
            }

            Text(manager.statusMessage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 16) {
            if !manager.isScanning && manager.triangleCount == 0 {
                Button {
                    manager.startScanning()
                } label: {
                    Label("Start Scanning", systemImage: "record.circle")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
            } else {
                Button {
                    saveScan()
                } label: {
                    if isSaving {
                        ProgressView()
                            .tint(.white)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .background(Color.accentColor, in: Capsule())
                    } else {
                        Label("Save Room Mesh", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .background(manager.triangleCount > 0 ? Color.accentColor : Color.gray, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                .disabled(manager.triangleCount == 0 || isSaving)
            }
        }
        .padding(.top, 8)
    }

    private var simulatorFallback: some View {
        VStack(spacing: 16) {
            Image(systemName: "lidar.and.camera")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)
            Text("LiDAR Room Scanner Unavailable")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text("ARKit SceneReconstruction requires a physical LiDAR-equipped iPhone Pro or iPad Pro.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private func pill(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.black.opacity(0.55), in: Capsule())
    }

    private func saveScan() {
        isSaving = true
        manager.stopScanning()
        Task {
            var createdProject: ScanProject?
            do {
                let formatter = DateFormatter()
                formatter.dateFormat = "MMM d, HH:mm"
                var project = try store.createProject(
                    name: "Room \(formatter.string(from: Date()))",
                    mode: .lidarRoom,
                    detail: .full
                )
                createdProject = project
                let modelFile = "model.\(MeshExportService.preferredModelExtension)"
                let dest = store.projectDirectory(for: project.id).appendingPathComponent(modelFile)
                let stats = try await manager.saveCapturedMesh(to: dest)
                project.modelFileName = modelFile
                project.status = .completed
                project.stats = stats
                store.update(project)
                isSaving = false
                savedProject = project
            } catch {
                if let createdProject {
                    store.delete(createdProject)
                }
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

#if !targetEnvironment(simulator)
private struct LiDARARViewContainer: UIViewRepresentable {
    let manager: LiDARSessionManager

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)
        manager.prepareCameraPreview(in: arView)
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {}
}
#endif
