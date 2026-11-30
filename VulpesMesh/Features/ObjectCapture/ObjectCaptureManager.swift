import Combine
import Foundation
import RealityKit
import SwiftUI

/// High-level stage of the Object Capture + Photogrammetry workflow.
public enum CaptureFlowStage: Equatable {
    case idle
    case ready
    case detectingBounds
    case capturing(pass: Int)
    case finishingCapture
    case reconstructing(progress: Double, stageLabel: String)
    case completed(URL)
    case failed(String)
}

/// Coordinates Apple's ObjectCaptureSession and PhotogrammetrySession for on-device 3D reconstruction.
@MainActor
public final class ObjectCaptureManager: ObservableObject {
    @Published public private(set) var stage: CaptureFlowStage = .idle
    @Published public private(set) var metrics = CaptureQualityMetrics()
    @Published public private(set) var isOverObject = false
    @Published public private(set) var feedbackMessage: String = "Point camera at the object"
    /// True once ObjectCaptureSession has fully finished writing images to disk.
    @Published public private(set) var captureFinished = false

    #if !targetEnvironment(simulator)
    @Published public private(set) var session: ObjectCaptureSession?
    private var stateObservationTask: Task<Void, Never>?
    private var feedbackObservationTask: Task<Void, Never>?
    private var shotObservationTask: Task<Void, Never>?
    #endif

    private var photogrammetryTask: Task<Void, Never>?
    private var currentPass: Int = 1

    public init() {}

    deinit {
        photogrammetryTask?.cancel()
        #if !targetEnvironment(simulator)
        stateObservationTask?.cancel()
        feedbackObservationTask?.cancel()
        shotObservationTask?.cancel()
        #endif
    }

    // MARK: - Capture Session Lifecycle

    public func startSession(imagesDirectory: URL, checkpointsDirectory: URL) {
        #if targetEnvironment(simulator)
        stage = .failed("Object Capture requires a physical iPhone/iPad with LiDAR (iOS 17+).")
        #else
        guard ObjectCaptureSession.isSupported else {
            stage = .failed("Object Capture is not supported on this device.")
            return
        }

        let newSession = ObjectCaptureSession()
        var config = ObjectCaptureSession.Configuration()
        config.checkpointDirectory = checkpointsDirectory
        config.isOverCaptureEnabled = true

        newSession.start(imagesDirectory: imagesDirectory, configuration: config)
        self.session = newSession
        self.currentPass = 1
        self.captureFinished = false
        self.stage = .ready

        observeSession(newSession)
        #endif
    }

    public func startDetection() {
        #if !targetEnvironment(simulator)
        _ = session?.startDetecting()
        #endif
    }

    public func startCapturing() {
        #if !targetEnvironment(simulator)
        session?.startCapturing()
        #endif
    }

    public func pauseCapture() {
        #if !targetEnvironment(simulator)
        session?.pause()
        #endif
    }

    public func resumeCapture() {
        #if !targetEnvironment(simulator)
        session?.resume()
        #endif
    }

    public func beginNewPassAfterFlip() {
        #if !targetEnvironment(simulator)
        currentPass += 1
        session?.beginNewScanPassAfterFlip()
        #endif
    }

    public func finishCapture() {
        #if !targetEnvironment(simulator)
        stage = .finishingCapture
        session?.finish()
        #endif
    }

    public func resetBoundingBox() {
        #if !targetEnvironment(simulator)
        session?.resetDetection()
        #endif
    }

    public func cancelAll() {
        photogrammetryTask?.cancel()
        photogrammetryTask = nil
        #if !targetEnvironment(simulator)
        stateObservationTask?.cancel()
        feedbackObservationTask?.cancel()
        shotObservationTask?.cancel()
        session?.cancel()
        session = nil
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
        // Release the capture session before reconstruction to free camera & memory.
        stateObservationTask?.cancel()
        feedbackObservationTask?.cancel()
        shotObservationTask?.cancel()
        session = nil

        photogrammetryTask = Task { [weak self] in
            guard let self else { return }
            do {
                var config = PhotogrammetrySession.Configuration()
                config.checkpointDirectory = checkpointsDirectory
                config.sampleOrdering = .sequential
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

    // MARK: - Private Observation Helpers

    #if !targetEnvironment(simulator)
    private func observeSession(_ session: ObjectCaptureSession) {
        stateObservationTask?.cancel()
        feedbackObservationTask?.cancel()
        shotObservationTask?.cancel()

        stateObservationTask = Task { [weak self] in
            for await state in session.stateUpdates {
                guard let self else { break }
                switch state {
                case .initializing:
                    self.stage = .idle
                case .ready:
                    self.stage = .ready
                case .detecting:
                    self.stage = .detectingBounds
                case .capturing:
                    self.stage = .capturing(pass: self.currentPass)
                case .finishing:
                    self.stage = .finishingCapture
                case .completed:
                    self.captureFinished = true
                    self.stage = .finishingCapture
                case .failed(let error):
                    self.stage = .failed(error.localizedDescription)
                @unknown default:
                    break
                }
            }
        }

        feedbackObservationTask = Task { [weak self] in
            for await feedback in session.feedbackUpdates {
                guard let self else { break }
                self.applyFeedback(feedback)
            }
        }

        shotObservationTask = Task { [weak self] in
            for await count in session.numberOfShotsTakenUpdates {
                guard let self else { break }
                self.metrics.capturedShots = count
                self.metrics.coveragePercent = min(100.0, Double(count) / Double(self.metrics.recommendedMinShots) * 100.0)
                self.metrics.thermalLevel = ThermalStatus(ProcessInfo.processInfo.thermalState)
            }
        }
    }

    private func applyFeedback(_ feedback: Set<ObjectCaptureSession.Feedback>) {
        if feedback.contains(.objectTooClose) {
            feedbackMessage = "Move slightly back from the object"
            metrics.trackingStable = true
        } else if feedback.contains(.objectTooFar) {
            feedbackMessage = "Move closer to fill the bounding box"
            metrics.trackingStable = true
        } else if feedback.contains(.movingTooFast) {
            feedbackMessage = "Slow down camera movement"
            metrics.sharpnessScore = 0.35
        } else if feedback.contains(.environmentLowLight) {
            feedbackMessage = "Low light — add illumination"
            metrics.exposureBiasEV = -1.8
        } else if feedback.contains(.environmentTooDark) {
            feedbackMessage = "Too dark for feature matching"
            metrics.exposureBiasEV = -2.5
        } else if feedback.contains(.outOfFieldOfView) {
            feedbackMessage = "Keep the object centered in frame"
        } else {
            feedbackMessage = "Steady — orbit smoothly around object"
            metrics.sharpnessScore = 0.9
            metrics.exposureBiasEV = 0.0
            metrics.trackingStable = true
        }
    }

    private static func mapDetail(_ detail: ReconstructionDetail) -> PhotogrammetrySession.Request.Detail {
        // iOS on-device PhotogrammetrySession supports the `.reduced` detail level.
        // Higher levels are reserved for a future Mac / cloud processing path.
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
