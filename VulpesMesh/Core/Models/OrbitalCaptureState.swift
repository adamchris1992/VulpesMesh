import Foundation

/// The three sequential elevation passes for full 360° object coverage.
public enum CaptureElevationPass: Int, CaseIterable, Equatable, Sendable {
    case eyeLevel = 1
    case lowAngle = 2
    case highAngle = 3

    public var title: String {
        switch self {
        case .eyeLevel: return "Eye Level"
        case .lowAngle: return "Low Angle"
        case .highAngle: return "High Angle"
        }
    }

    public var instruction: String {
        switch self {
        case .eyeLevel: return "Walk around the object at eye level"
        case .lowAngle: return "Lower your phone, tilt slightly up & orbit"
        case .highAngle: return "Raise your phone, aim down & orbit"
        }
    }

    public var shortLabel: String {
        "Pass \(rawValue)/\(Self.allCases.count)"
    }

    public var next: CaptureElevationPass? {
        CaptureElevationPass(rawValue: rawValue + 1)
    }
}

/// Tracks 360° orbital sector coverage, live wheel rotation, and 3-pass progression.
public struct OrbitalWheelState: Equatable, Sendable {
    public let sectorCount: Int
    public let completionThreshold: Int
    public private(set) var flipSet: Int = 1
    public private(set) var currentPass: CaptureElevationPass = .eyeLevel
    public private(set) var currentAngleDegrees: Double = 0
    public private(set) var coveredSectors: Set<Int> = []
    public private(set) var allPassesComplete: Bool = false
    public private(set) var lastCaptureDate: Date = .distantPast

    public init(sectorCount: Int = 36, completionThreshold: Int = 32) {
        self.sectorCount = max(8, sectorCount)
        self.completionThreshold = min(max(1, completionThreshold), self.sectorCount)
    }

    /// Normalized angle in [0, 360).
    public static func normalizeDegrees(_ degrees: Double) -> Double {
        let mod = degrees.truncatingRemainder(dividingBy: 360.0)
        return mod < 0 ? mod + 360.0 : mod
    }

    public func sectorIndex(for degrees: Double) -> Int {
        let normalized = Self.normalizeDegrees(degrees)
        let sectorSize = 360.0 / Double(sectorCount)
        let index = Int(floor(normalized / sectorSize))
        return min(max(0, index), sectorCount - 1)
    }

    public var currentSector: Int {
        sectorIndex(for: currentAngleDegrees)
    }

    public var passProgress: Double {
        min(1.0, Double(coveredSectors.count) / Double(completionThreshold))
    }

    public var isCurrentPassFull: Bool {
        coveredSectors.count >= completionThreshold
    }

    public mutating func updateAngle(degrees: Double) {
        currentAngleDegrees = Self.normalizeDegrees(degrees)
    }

    /// Returns true when auto-capture should fire for the current camera angle.
    public func shouldAutoCapture(
        at degrees: Double,
        now: Date = Date(),
        minInterval: TimeInterval = 0.45
    ) -> Bool {
        guard !allPassesComplete else { return false }
        guard now.timeIntervalSince(lastCaptureDate) >= minInterval else { return false }
        let sector = sectorIndex(for: degrees)
        return !coveredSectors.contains(sector)
    }

    /// Records a captured photo at the given angle and returns whether the current pass just filled.
    @discardableResult
    public mutating func recordShot(at degrees: Double, now: Date = Date()) -> Bool {
        let normalized = Self.normalizeDegrees(degrees)
        currentAngleDegrees = normalized
        lastCaptureDate = now
        coveredSectors.insert(sectorIndex(for: normalized))
        return isCurrentPassFull
    }

    /// Advances to the next elevation pass, or marks the 3-pass set complete after High Angle.
    public mutating func advanceToNextPass() {
        if let next = currentPass.next {
            currentPass = next
            coveredSectors.removeAll()
        } else {
            allPassesComplete = true
        }
    }

    /// Clears coverage for the active pass so the user can redo it without losing earlier passes.
    public mutating func redoCurrentPass() {
        coveredSectors.removeAll()
        allPassesComplete = false
    }

    /// Starts a new 3-pass set after flipping the object upside-down.
    public mutating func startFlippedSet() {
        flipSet += 1
        currentPass = .eyeLevel
        coveredSectors.removeAll()
        allPassesComplete = false
    }

    public mutating func reset() {
        flipSet = 1
        currentPass = .eyeLevel
        currentAngleDegrees = 0
        coveredSectors.removeAll()
        allPassesComplete = false
        lastCaptureDate = .distantPast
    }
}
