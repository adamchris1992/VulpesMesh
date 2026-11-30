import ARKit
import RealityKit
import SwiftUI

/// Guided 3-pass Object Capture screen with AR camera preview, turning orbital wheel,
/// auto/manual high-res capture, and on-device reconstruction trigger.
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
                ARCameraPreviewView(session: manager.arSession)
                    .ignoresSafeArea()
                #else
                simulatorFallbackView
                #endif

                if case .ready = manager.stage {
                    centerReticle
                }

                VStack(spacing: 12) {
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
                UIApplication.shared.isIdleTimerDisabled = true
                setupNewProject()
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                manager.cancelAll()
            }
            .onChange(of: manager.didCompleteAllPasses) { _, completed in
                if completed {
                    showReconstructionSheet = true
                }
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
                manager.resetScan()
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

    private var centerReticle: some View {
        Circle()
            .strokeBorder(.white.opacity(0.85), lineWidth: 2)
            .background(Circle().fill(.white.opacity(0.15)))
            .frame(width: 24, height: 24)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var bottomControls: some View {
        switch manager.stage {
        case .ready:
            Button {
                manager.startCapturing()
            } label: {
                Label("Start Scan", systemImage: "viewfinder")
                    .font(.headline)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 14)
                    .background(Color.accentColor, in: Capsule())
                    .foregroundStyle(.white)
            }
            .padding(.top, 8)

        case .capturing:
            VStack(spacing: 12) {
                HStack(alignment: .center, spacing: 16) {
                    // Shot counter (bottom-left, matching diagnostic layout)
                    VStack(spacing: 3) {
                        Image(systemName: "photo.stack")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                        Text("\(manager.metrics.capturedShots)/\(manager.metrics.recommendedMinShots)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 68)

                    Spacer()

                    // Turning orbital wheel (bottom-center)
                    OrbitalWheelView(wheelState: manager.wheelState)

                    Spacer()

                    // Auto toggle + Manual Shutter (bottom-right)
                    HStack(spacing: 10) {
                        Button {
                            manager.isAutoCaptureEnabled.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Text("A")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(width: 16, height: 16)
                                    .background(manager.isAutoCaptureEnabled ? Color.white : Color.gray, in: Circle())
                                Text("Auto")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                manager.isAutoCaptureEnabled ? Color.black.opacity(0.65) : Color.black.opacity(0.35),
                                in: Capsule()
                            )
                        }

                        Button {
                            manager.captureManualPhoto()
                        } label: {
                            ZStack {
                                Circle()
                                    .strokeBorder(.white, lineWidth: 2.5)
                                    .frame(width: 44, height: 44)
                                Circle()
                                    .fill(.white)
                                    .frame(width: 34, height: 34)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)

                // Pass progression / finish controls
                HStack(spacing: 14) {
                    Button {
                        manager.advanceToNextPass()
                    } label: {
                        Label(
                            manager.wheelState.currentPass.next != nil ? "Next Angle" : "Complete Scan",
                            systemImage: manager.wheelState.currentPass.next != nil ? "chevron.right.circle" : "checkmark.circle"
                        )
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .foregroundStyle(.white)
                    }

                    if manager.metrics.capturedShots >= 12 {
                        Button {
                            manager.finishCapture()
                            showReconstructionSheet = true
                        } label: {
                            Label("Finish Now", systemImage: "cube.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.accentColor, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                }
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
            .padding(.top, 8)

        default:
            EmptyView()
        }
    }

    private var simulatorFallbackView: some View {
        VStack(spacing: 16) {
            Image(systemName: "cube.transparent")
                .font(.system(size: 56))
                .foregroundStyle(Color.accentColor)
            Text("Object Capture Camera Unavailable")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
            Text("ARKit Object Capture requires a physical iPhone/iPad (iOS 17+).")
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

#if !targetEnvironment(simulator)
private struct ARCameraPreviewView: UIViewRepresentable {
    let session: ARSession

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.session = session
        view.automaticallyUpdatesLighting = true
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}
#endif
