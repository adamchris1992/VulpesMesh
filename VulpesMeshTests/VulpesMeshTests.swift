import ModelIO
import XCTest
@testable import VulpesMesh

final class VulpesMeshTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VulpesMeshTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    @MainActor
    func testProjectStorePersistenceAndDemoCreation() throws {
        let store = ProjectStore(rootDirectory: tempDir)
        XCTAssertTrue(store.projects.isEmpty)

        let demo = try store.createDemoProject(name: "Test Fox Core")
        XCTAssertEqual(store.projects.count, 1)
        XCTAssertTrue(demo.status.isCompleted)
        XCTAssertNotNil(demo.stats)
        XCTAssertGreaterThan(demo.stats?.vertexCount ?? 0, 0)
        XCTAssertGreaterThan(demo.stats?.triangleCount ?? 0, 0)

        // Reload from disk in a fresh store instance
        let reloadedStore = ProjectStore(rootDirectory: tempDir)
        XCTAssertEqual(reloadedStore.projects.count, 1)
        XCTAssertEqual(reloadedStore.projects.first?.name, "Test Fox Core")

        reloadedStore.delete(demo)
        XCTAssertTrue(reloadedStore.projects.isEmpty)
    }

    func testMeshExportFormatsAndScaling() throws {
        let exporter = MeshExportService()
        let sourceURL = tempDir.appendingPathComponent("source.\(MeshExportService.preferredModelExtension)")
        let sourceStats = try exporter.createSampleMesh(at: sourceURL)

        XCTAssertGreaterThan(sourceStats.vertexCount, 0)
        XCTAssertGreaterThan(sourceStats.triangleCount, 0)
        XCTAssertGreaterThan(sourceStats.fileSizeBytes, 0)

        for format in ExportFormat.allCases where MDLAsset.canExportFileExtension(format.fileExtension) {
            let destURL = tempDir.appendingPathComponent("exported.\(format.fileExtension)")
            let options = ExportOptions(
                format: format,
                unit: .centimeters,
                upAxis: .zUp,
                applyUserTransform: true
            )
            let resultURL = try exporter.export(
                sourceURL: sourceURL,
                to: destURL,
                options: options,
                transform: ScanTransform(scaleFactor: 2.0)
            )
            XCTAssertTrue(FileManager.default.fileExists(atPath: resultURL.path), "Missing export for \(format.rawValue)")
        }
    }

    func testCaptureQualityMetricsThresholds() {
        var metrics = CaptureQualityMetrics(
            sharpnessScore: 0.9,
            exposureBiasEV: 0.2,
            trackingStable: true
        )
        XCTAssertEqual(metrics.sharpnessLevel, .optimal)
        XCTAssertEqual(metrics.exposureLevel, .optimal)
        XCTAssertTrue(metrics.overallReady)

        metrics.sharpnessScore = 0.2
        XCTAssertEqual(metrics.sharpnessLevel, .warning)
        XCTAssertFalse(metrics.overallReady)
    }

    func testOrbitalWheelRotationAndThreePassProgression() {
        var wheel = OrbitalWheelState(sectorCount: 12, completionThreshold: 12)
        XCTAssertEqual(wheel.currentPass, .eyeLevel)
        XCTAssertFalse(wheel.allPassesComplete)

        // Angle normalization and live rotation
        wheel.updateAngle(degrees: -30)
        XCTAssertEqual(wheel.currentAngleDegrees, 330, accuracy: 0.001)
        XCTAssertEqual(wheel.sectorIndex(for: 359), 11)

        // Auto-capture gating respects minInterval and already-covered sectors
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(wheel.shouldAutoCapture(at: 0, now: t0, minInterval: 0.45))
        wheel.recordShot(at: 0, now: t0)
        XCTAssertFalse(wheel.shouldAutoCapture(at: 15, now: t0.addingTimeInterval(0.2), minInterval: 0.45))
        XCTAssertFalse(wheel.shouldAutoCapture(at: 5, now: t0.addingTimeInterval(1.0), minInterval: 0.45))
        XCTAssertTrue(wheel.shouldAutoCapture(at: 35, now: t0.addingTimeInterval(1.0), minInterval: 0.45))

        // Fill Pass 1 (Eye Level) -> Pass 2 (Low Angle) -> Pass 3 (High Angle) -> Done
        for i in 1..<12 {
            let full = wheel.recordShot(at: Double(i) * 30.0, now: t0.addingTimeInterval(Double(i)))
            XCTAssertEqual(full, i == 11)
        }
        XCTAssertTrue(wheel.isCurrentPassFull)

        wheel.advanceToNextPass()
        XCTAssertEqual(wheel.currentPass, .lowAngle)
        XCTAssertTrue(wheel.coveredSectors.isEmpty)

        wheel.advanceToNextPass()
        XCTAssertEqual(wheel.currentPass, .highAngle)
        XCTAssertFalse(wheel.allPassesComplete)

        wheel.advanceToNextPass()
        XCTAssertTrue(wheel.allPassesComplete)

        // Redo pass clears current pass coverage; flipped set increments flipSet and resets to eyeLevel
        wheel.redoCurrentPass()
        XCTAssertFalse(wheel.allPassesComplete)
        XCTAssertTrue(wheel.coveredSectors.isEmpty)

        wheel.startFlippedSet()
        XCTAssertEqual(wheel.flipSet, 2)
        XCTAssertEqual(wheel.currentPass, .eyeLevel)
        XCTAssertFalse(wheel.allPassesComplete)
    }
}
