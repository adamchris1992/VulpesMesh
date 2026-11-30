import SwiftUI

/// Configures and monitors on-device PhotogrammetrySession 3D reconstruction.
public struct ReconstructionView: View {
    public let project: ScanProject
    @Binding public var detail: ReconstructionDetail
    @ObservedObject public var store: ProjectStore
    @ObservedObject public var manager: ObjectCaptureManager
    public var onComplete: () -> Void

    @State private var hasStarted = false
    private let exporter = MeshExportService()

    public init(
        project: ScanProject,
        detail: Binding<ReconstructionDetail>,
        store: ProjectStore,
        manager: ObjectCaptureManager,
        onComplete: @escaping () -> Void
    ) {
        self.project = project
        self._detail = detail
        self.store = store
        self.manager = manager
        self.onComplete = onComplete
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if !hasStarted {
                    configurationView
                } else {
                    progressView
                }
            }
            .padding(24)
            .navigationTitle("3D Reconstruction")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        manager.cancelAll()
                        onComplete()
                    }
                }
            }
        }
    }

    private var configurationView: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Select Reconstruction Quality")
                .font(.title3.weight(.semibold))

            ForEach(ReconstructionDetail.allCases) { option in
                Button {
                    detail = option
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option.displayName)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(option.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: detail == option ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(detail == option ? Color.accentColor : .secondary)
                    }
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                }
            }

            Spacer()

            Button {
                startReconstruction()
            } label: {
                Text(manager.captureFinished ? "Build 3D Model" : "Saving captured images…")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(manager.captureFinished ? Color.accentColor : Color.gray, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.white)
            }
            .disabled(!manager.captureFinished)
        }
    }

    @ViewBuilder
    private var progressView: some View {
        switch manager.stage {
        case .reconstructing(let progress, let label):
            VStack(spacing: 20) {
                ProgressView(value: progress) {
                    Text(label)
                        .font(.headline)
                }
                .progressViewStyle(.linear)

                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.accentColor)

                Text("Keep VulpesMesh open while Neural Engine & GPU bake your mesh and PBR textures.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

        case .completed(let url):
            VStack(spacing: 16) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.green)
                Text("Mesh Ready!")
                    .font(.title2.weight(.bold))
                Button("Open in 3D Library") {
                    finalizeProject(modelURL: url)
                    onComplete()
                }
                .buttonStyle(.borderedProminent)
            }

        case .failed(let message):
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.red)
                Text("Reconstruction Failed")
                    .font(.title3.weight(.bold))
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

        default:
            ProgressView("Preparing…")
        }
    }

    private func startReconstruction() {
        hasStarted = true
        let outputURL = store.projectDirectory(for: project.id).appendingPathComponent("model.usdz")
        manager.reconstruct(
            imagesDirectory: store.imagesDirectory(for: project.id),
            checkpointsDirectory: store.checkpointsDirectory(for: project.id),
            outputURL: outputURL,
            detail: detail
        )
    }

    private func finalizeProject(modelURL: URL) {
        var updated = project
        updated.detail = detail
        updated.modelFileName = modelURL.lastPathComponent
        updated.status = .completed
        updated.imageCount = manager.metrics.capturedShots
        updated.stats = try? exporter.inspectMesh(at: modelURL)
        store.update(updated)
    }
}
