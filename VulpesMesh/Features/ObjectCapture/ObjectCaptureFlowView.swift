import RealityKit
import SwiftUI

/// Guided Object Capture screen with AR bounding box, multi-pass support, and reconstruction trigger.
public struct ObjectCaptureFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: ProjectStore
    @StateObject private var manager = ObjectCaptureManager()

    @State private var project: ScanProject?
    @State private var selectedDetail: ReconstructionDetail = .medium
    @State private var showReconstructionSheet = false
    @State private var scanName: String = "Object Scan"

    public init(store: ProjectStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                #if !targetEnvironment(simulator)
                if let session = manager.session {
                    ObjectCaptureView(session: session)
                        .ignoresSafeArea()
                }
                #else
                simulatorFallbackView
                #endif

                VStack {
                    topBar
                    Spacer()
                    CaptureHUDView(
                        metrics: manager.metrics,
                        feedbackMessage: manager.feedbackMessage,
                        passNumber: activePassNumber
                    )
                    bottomControls
                }
                .padding(.vertical, 12)
            }
            .navigationBarHidden(true)
            .onAppear {
                setupNewProject()
            }
            .onDisappear {
                manager.cancelAll()
            }
            .sheet(isPresented: $showReconstructionSheet) {
                if let project {
                    ReconstructionView(
                        project: project,
                        detail: $selectedDetail,
                        store: store,
                        manager: manager,
                        onComplete: {
                            showReconstructionSheet = false
                            dismiss()
                        }
                    )
                }
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                manager.cancelAll()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.55), in: Circle())
            }

            Spacer()

            Text(scanName)
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.black.opacity(0.55), in: Capsule())

            Spacer()

            Button {
                manager.resetBoundingBox()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.55), in: Circle())
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var bottomControls: some View {
        HStack(spacing: 16) {
            switch manager.stage {
            case .ready:
                Button {
                    manager.startDetection()
                } label: {
                    Label("Detect Object", systemImage: "viewfinder")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }

            case .detectingBounds:
                Button {
                    manager.startCapturing()
                } label: {
                    Label("Start Capture", systemImage: "record.circle")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(Color.green, in: Capsule())
                        .foregroundStyle(.white)
                }

            case .capturing:
                Button {
                    manager.beginNewPassAfterFlip()
                } label: {
                    Label("Flip / Pass", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(.white)
                }

                Button {
                    manager.finishCapture()
                    showReconstructionSheet = true
                } label: {
                    Label("Finish", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }

            case .finishingCapture:
                Button {
                    showReconstructionSheet = true
                } label: {
                    Label("Reconstruct 3D", systemImage: "cube.fill")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }

            default:
                EmptyView()
            }
        }
        .padding(.top, 8)
    }

    private var simulatorFallbackView: some View {
        VStack(spacing: 16) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)
            Text("Object Capture Camera Unavailable")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text("Apple ObjectCaptureSession requires a physical iPhone/iPad with LiDAR (iOS 17+).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                _ = try? store.createDemoProject(name: "Demo Object Scan")
                dismiss()
            } label: {
                Label("Generate Demo 3D Scan Instead", systemImage: "wand.and.stars")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
        }
    }

    private var activePassNumber: Int? {
        if case .capturing(let pass) = manager.stage {
            return pass
        }
        return nil
    }

    private func setupNewProject() {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, HH:mm"
        scanName = "Scan \(formatter.string(from: Date()))"

        guard let created = try? store.createProject(name: scanName, mode: .objectCapture, detail: selectedDetail) else {
            return
        }
        self.project = created
        manager.startSession(
            imagesDirectory: store.imagesDirectory(for: created.id),
            checkpointsDirectory: store.checkpointsDirectory(for: created.id)
        )
    }
}
