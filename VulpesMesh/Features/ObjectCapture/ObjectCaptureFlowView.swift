import ARKit
import RealityKit
import SwiftUI

/// Guided 3-pass Object Capture screen with top telemetry HUD, unobstructed turning orbital wheel,
/// Auto/Manual shutter slider, pass redo, and optional object-flip pass set.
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

                VStack(spacing: 10) {
                    topBar

                    CaptureHUDView(
                        metrics: manager.metrics,
                        feedbackMessage: manager.feedbackMessage,
                        passNumber: activePassNumber
                    )

                    Spacer()

                    if case .awaitingFlipDecision = manager.stage {
                        flipDecisionCard
                    }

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

            Text(manager.wheelState.flipSet > 1 ? "Set \(manager.wheelState.flipSet) • \(scanName)" : scanName)
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(.black.opacity(0.55), in: Capsule())

            Spacer()

            Button {
                if case .capturing = manager.stage {
                    manager.redoCurrentPass()
                } else {
                    manager.resetScan()
                }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.black.opacity(0.55), in: Circle())
            }
            .accessibilityLabel("Redo Pass")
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

    private var flipDecisionCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 40))
                .foregroundStyle(Color.accentColor)

            Text("All 3 Angles Complete")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            Text("Flip the object upside-down to scan another 3-angle set for the bottom, or finish now to combine and build your 3D model.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)

            HStack(spacing: 12) {
                Button {
                    manager.startFlippedPassSet()
                } label: {
                    Label("Flip & Scan", systemImage: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }

                Button {
                    manager.finishAfterPasses()
                } label: {
                    Label("Finish", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(.white.opacity(0.2), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 24)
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
            .padding(.bottom, 8)

        case .capturing:
            VStack(spacing: 14) {
                // Unobstructed turning orbital wheel
                OrbitalWheelView(wheelState: manager.wheelState, diameter: 140)

                // Auto / Manual shutter slider + Manual shutter button + optional early Finish
                HStack(spacing: 14) {
                    Picker("Shutter Mode", selection: $manager.isAutoCaptureEnabled) {
                        Text("Auto").tag(true)
                        Text("Manual").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

                    Button {
                        manager.captureManualPhoto()
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(.white, lineWidth: 2.5)
                                .frame(width: 48, height: 48)
                            Circle()
                                .fill(.white)
                                .frame(width: 38, height: 38)
                        }
                    }
                    .accessibilityLabel("Take Photo")

                    if manager.metrics.capturedShots >= 12 {
                        Button {
                            manager.finishAfterPasses()
                        } label: {
                            Label("Finish", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Color.accentColor, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.bottom, 6)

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
            .padding(.bottom, 8)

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
