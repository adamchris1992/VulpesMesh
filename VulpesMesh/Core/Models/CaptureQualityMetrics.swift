import Foundation

/// Quality tier for real-time capture guidance.
public enum QualityLevel: String, Equatable, Sendable {
    case optimal
    case acceptable
    case warning

    public var label: String {
        switch self {
        case .optimal: return "Optimal"
        case .acceptable: return "Good"
        case .warning: return "Adjust"
        }
    }
}

/// Real-time telemetry surfaced on the capture HUD to prevent blurry or under-covered scans.
public struct CaptureQualityMetrics: Equatable, Sendable {
    public var sharpnessScore: Double
    public var exposureBiasEV: Double
    public var trackingStable: Bool
    public var coveragePercent: Double
    public var capturedShots: Int
    public var recommendedMinShots: Int
    public var thermalLevel: ThermalStatus

    public init(
        sharpnessScore: Double = 1.0,
        exposureBiasEV: Double = 0.0,
        trackingStable: Bool = true,
        coveragePercent: Double = 0.0,
        capturedShots: Int = 0,
        recommendedMinShots: Int = 40,
        thermalLevel: ThermalStatus = .nominal
    ) {
        self.sharpnessScore = sharpnessScore
        self.exposureBiasEV = exposureBiasEV
        self.trackingStable = trackingStable
        self.coveragePercent = coveragePercent
        self.capturedShots = capturedShots
        self.recommendedMinShots = recommendedMinShots
        self.thermalLevel = thermalLevel
    }

    public var sharpnessLevel: QualityLevel {
        if sharpnessScore >= 0.75 { return .optimal }
        if sharpnessScore >= 0.45 { return .acceptable }
        return .warning
    }

    public var exposureLevel: QualityLevel {
        let absEV = abs(exposureBiasEV)
        if absEV <= 0.7 { return .optimal }
        if absEV <= 1.5 { return .acceptable }
        return .warning
    }

    public var overallReady: Bool {
        trackingStable && sharpnessLevel != .warning && exposureLevel != .warning
    }
}

/// Cross-platform representation of ProcessInfo.ThermalState for HUD display.
public enum ThermalStatus: String, Equatable, Sendable {
    case nominal
    case fair
    case serious
    case critical

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }

    public var displayName: String {
        switch self {
        case .nominal: return "Cool"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Thermal Limit"
        }
    }
}
