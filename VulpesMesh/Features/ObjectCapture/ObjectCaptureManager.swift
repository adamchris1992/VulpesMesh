import ARKit
import Combine
import CoreImage
import Foundation
import RealityKit
import SwiftUI
import UIKit

/// High-level stage of the Object Capture + Photogrammetry workflow.
public enum CaptureFlowStage: Equatable {
    case idle
    case ready
    case capturing(pass: Int)
    case finishingCapture
    case reconstructing(progress: Double, stageLabel: String)
    case completed(URL)
    case failed(String)
}

/// Coordinates ARKit high-resolution multi-pass capture with a 360° orbital wheel
/// and on-device PhotogrammetrySession 3D reconstruction.
@MainActor
public final class ObjectCaptureManager: ObservableObject {
    @Published public private(set) var stage: CaptureFlowStage = .idle
    @Published public private(set) var metrics = CaptureQualityMetrics(recommendedMinShots: 96)
    @Published public private(set) var wheelState = OrbitalWheelState()
    @Published public var isAutoCaptureEnabled: Bool = true
    @Published public private(set) var feedbackMessage: String = "Center your object and tap Start Scan"
    @Published public private(set) var captureFinished = false
    @Published public private(set) var didCompleteAllPasses = false
    @Published public private(set) var lastShotPulse: Int = 0

    private var imagesDirectory: URL?
    private var photogrammetryTask: Task<Void, Never>?
    private var isCapturingFrame = false
    private var targetCenter: SIMD3<Float>?
    private let ciContext = CIContext()

    #if !targetEnvironment(simulator)
    public let arSession = ARSession()
    private var delegateProxy: ARSessionDelegateProxy?
    #endif

    public init() {}

    deinit {
        photogrammetryTask?.cancel()
        #if !targetEnvironment(simulator)
        arSession.pause()
        #endif
    }

    // MARK: - Capture Session Lifecycle

    public func startSession(imagesDirectory: URL, checkpointsDirectory: URL) {
        self.imagesDirectory = imagesDirectory
        self.wheelState.reset()
        self.metrics = CaptureQualityMetrics(recommendedMinShots: wheelState.completionThreshold * 3)
        self.captureFinished = false
        self.didCompleteAllPasses = false
        self.targetCenter = nil

        #if targetEnvironment(simulator)
        stage = .failed("Object Capture requires a physical iPhone/iPad with ARKit (iOS 17+).")
        #else
        let proxy = ARSessionDelegateProxy { [weak self] frame in
            Task { @MainActor [weak self] in
                self?.handleARFrame(frame)
            }
        }
        self.delegateProxy = proxy
        arSession.delegate = proxy

        let config = ARWorldTrackingConfiguration()
        if let highResFormat = ARWorldTrackingConfiguration.recommendedVideoFormatForHighResolutionFrameCapturing {
            config.videoFormat = highResFormat
        }
        config.isLightEstimationEnabled = true
        config.planeDetection = [.horizontal, .vertical]

        arSession.run(config, options: [.resetTracking, .removeExistingAnchors])
        stage = .ready
        feedbackMessage = "Aim at the object and tap Start Scan"
        #endif
    }

    public func startCapturing() {
        #if !targetEnvironment(simulator)
        if let frame = arSession.currentFrame {
            targetCenter = Self.estimateTargetCenter(from: frame)
        }
        #endif
        wheelState.reset()
        didCompleteAllPasses = false
        stage = .capturing(pass: wheelState.currentPass.rawValue)
        feedbackMessage = wheelState.currentPass.instruction
    }

    public func advanceToNextPass() {
        wheelState.advanceToNextPass()
        if wheelState.allPassesComplete {
            didCompleteAllPasses = true
            finishCapture()
        } else {
            stage = .capturing(pass: wheelState.currentPass.rawValue)
            feedbackMessage = wheelState.currentPass.instruction
            #if !targetEnvironment(simulator)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #endif
        }
    }

    public func captureManualPhoto() {
        guard case .capturing = stage else { return }
        #if !targetEnvironment(simulator)
        captureHighResFrame(at: wheelState.currentAngleDegrees)
        #endif
    }

    public func finishCapture() {
        #if !targetEnvironment(simulator)
        arSession.pause()
        #endif
        captureFinished = true
        stage = .finishingCapture
    }

    public func resetScan() {
        wheelState.reset()
        metrics.capturedShots = 0
        metrics.coveragePercent = 0
        didCompleteAllPasses = false
        captureFinished = false
        #if !targetEnvironment(simulator)
        if let frame = arSession.currentFrame {
            targetCenter = Self.estimateTargetCenter(from: frame)
        }
        #endif
        stage = .ready
        feedbackMessage = "Aim at the object and tap Start Scan"
    }

    public func cancelAll() {
        photogrammetryTask?.cancel()
        photogrammetryTask = nil
        #if !targetEnvironment(simulator)
        arSession.pause()
        delegateProxy = nil
        #endif
        stage = .idle
    }

    // MARK: - Photogrammetry Reconstruction

    public func reconstruct(
        imagesDirectory: URL,
        checkpointsDirectory: URL,
        outputURL: URL,
        detail: ReconstructionDetail
    ) {
        photogrammetryTask?.cancel()
        stage = .reconstructing(progress: 0.0, stageLabel: "Initializing Photogrammetry…")

        #if targetEnvironment(simulator)
        stage = .failed("On-device PhotogrammetrySession requires a physical iOS 17+ device.")
        #else
        arSession.pause()

        photogrammetryTask = Task { [weak self] in
            guard let self else { return }
            do {
                var config = PhotogrammetrySession.Configuration()
                config.checkpointDirectory = checkpointsDirectory
                config.sampleOrdering = .unordered
                config.featureSensitivity = .normal

                let pgSession = try PhotogrammetrySession(input: imagesDirectory, configuration: config)
                let pgDetail = Self.mapDetail(detail)
                let request = PhotogrammetrySession.Request.modelFile(url: outputURL, detail: pgDetail)
                try pgSession.process(requests: [request])

                for try await output in pgSession.outputs {
                    try Task.checkCancellation()
                    switch output {
                    case .processingComplete:
                        self.stage = .completed(outputURL)
                    case .requestProgress(_, let fractionComplete):
                        let label = Self.stageDescription(for: fractionComplete)
                        self.stage = .reconstructing(progress: fractionComplete, stageLabel: label)
                    case .requestComplete(_, _):
                        self.stage = .completed(outputURL)
                    case .requestError(_, let error):
                        self.stage = .failed(error.localizedDescription)
                    case .inputComplete:
                        self.stage = .reconstructing(progress: 0.05, stageLabel: "Aligning cameras…")
                    case .processingCancelled:
                        self.stage = .idle
                    case .invalidSample(_, let reason):
                        self.feedbackMessage = "Skipped frame: \(reason)"
                    case .skippedSample:
                        break
                    case .automaticDownsampling:
                        self.feedbackMessage = "Downsampling images for thermal/memory headroom"
                    default:
                        break
                    }
                }
            } catch is CancellationError {
                self.stage = .idle
            } catch {
                self.stage = .failed(error.localizedDescription)
            }
        }
        #endif
    }

    // MARK: - Private ARFrame Handling

    #if !targetEnvironment(simulator)
    private func handleARFrame(_ frame: ARFrame) {
        metrics.thermalLevel = ThermalStatus(ProcessInfo.processInfo.thermalState)

        let trackingNormal: Bool
        switch frame.camera.trackingState {
        case .normal:
            trackingNormal = true
            metrics.trackingStable = true
            metrics.sharpnessScore = 0.9
        case .limited(let reason):
            trackingNormal = false
            metrics.trackingStable = false
            switch reason {
            case .excessiveMotion:
                feedbackMessage = "Slow down camera movement"
                metrics.sharpnessScore = 0.35
            case .insufficientFeatures:
                feedbackMessage = "Point at a textured area with more detail"
            case .initializing, .relocalizing:
                feedbackMessage = "Move phone slightly to initialize tracking"
            @unknown default:
                feedbackMessage = "Stabilizing tracking…"
            }
        case .notAvailable:
            trackingNormal = false
            metrics.trackingStable = false
            feedbackMessage = "Camera tracking unavailable"
        }

        if let lightEstimate = frame.lightEstimate, lightEstimate.ambientIntensity < 250 {
            metrics.exposureBiasEV = -1.6
            if trackingNormal {
                feedbackMessage = "Low light — add illumination if possible"
            }
        } else {
            metrics.exposureBiasEV = 0.0
            if trackingNormal, case .capturing = stage {
                feedbackMessage = wheelState.currentPass.instruction
            }
        }

        guard case .capturing = stage else { return }

        let angle = computeOrbitAngleDegrees(from: frame)
        wheelState.updateAngle(degrees: angle)

        if isAutoCaptureEnabled,
           trackingNormal,
           !isCapturingFrame,
           wheelState.shouldAutoCapture(at: angle) {
            captureHighResFrame(at: angle)
        }
    }

    private func computeOrbitAngleDegrees(from frame: ARFrame) -> Double {
        let transform = frame.camera.transform
        let camPos = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)

        if let center = targetCenter {
            let dx = Double(camPos.x - center.x)
            let dz = Double(camPos.z - center.z)
            if hypot(dx, dz) > 0.15 {
                let radians = atan2(dx, dz)
                return OrbitalWheelState.normalizeDegrees(radians * 180.0 / .pi)
            }
        }

        // Fallback to camera forward yaw if very close to target center
        let forward = SIMD3<Float>(-transform.columns.2.x, 0, -transform.columns.2.z)
        let radians = atan2(Double(forward.x), Double(forward.z))
        return OrbitalWheelState.normalizeDegrees(radians * 180.0 / .pi)
    }

    private static func estimateTargetCenter(from frame: ARFrame) -> SIMD3<Float> {
        let transform = frame.camera.transform
        let camPos = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        let forward = SIMD3<Float>(-transform.columns.2.x, -transform.columns.2.y, -transform.columns.2.z)
        return camPos + normalize(forward) * 0.85
    }

    private func captureHighResFrame(at angleDegrees: Double) {
        guard !isCapturingFrame, let imagesDirectory else { return }
        isCapturingFrame = true

        let shotIndex = metrics.capturedShots + 1
        let fileURL = imagesDirectory.appendingPathComponent(String(format: "shot_%04d.jpg", shotIndex))

        arSession.captureHighResolutionFrame { [weak self] frame, error in
            guard let self else { return }

            guard error == nil, let frame else {
                Task { @MainActor [weak self] in
                    self?.isCapturingFrame = false
                }
                return
            }

            let pixelBuffer = frame.capturedImage
            let context = self.ciContext

            DispatchQueue.global(qos: .userInitiated).async {
                let ciImage = CIImage(cvPixelBuffer: pixelBuffer).oriented(.right)
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                let jpegData = context.jpegRepresentation(
                    of: ciImage,
                    colorSpace: colorSpace,
                    options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.92]
                )

                var saved = false
                if let jpegData {
                    do {
                        try jpegData.write(to: fileURL, options: .atomic)
                        saved = true
                    } catch {
                        saved = false
                    }
                }

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isCapturingFrame = false
                    guard saved else { return }

                    self.metrics.capturedShots += 1
                    self.lastShotPulse += 1

                    let passFull = self.wheelState.recordShot(at: angleDegrees)
                    let completedPasses = self.wheelState.currentPass.rawValue - 1
                    let overallProgress = (Double(completedPasses) + self.wheelState.passProgress) / 3.0
                    self.metrics.coveragePercent = min(100.0, overallProgress * 100.0)

                    UIImpactFeedbackGenerator(style: .light).impactOccurred()

                    if passFull {
                        self.advanceToNextPass()
                    }
                }
            }
        }
    }

    private static func mapDetail(_ detail: ReconstructionDetail) -> PhotogrammetrySession.Request.Detail {
        return .reduced
    }

    private static func stageDescription(for progress: Double) -> String {
        switch progress {
        case ..<0.25: return "Feature extraction & camera alignment…"
        case ..<0.55: return "Dense point cloud & depth fusion…"
        case ..<0.80: return "Surface meshing & topology…"
        default: return "PBR texture baking & USDZ packaging…"
        }
    }
    #endif
}

#if !targetEnvironment(simulator)
private final class ARSessionDelegateProxy: NSObject, ARSessionDelegate {
    private let onFrame: (ARFrame) -> Void

    init(onFrame: @escaping (ARFrame) -> Void) {
        self.onFrame = onFrame
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        onFrame(frame)
    }
}
#endif
