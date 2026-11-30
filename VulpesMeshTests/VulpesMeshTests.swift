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
}
