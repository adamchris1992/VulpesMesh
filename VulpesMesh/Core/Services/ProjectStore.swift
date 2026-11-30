import Foundation

/// Persistent file-system repository for all VulpesMesh scan projects.
@MainActor
public final class ProjectStore: ObservableObject {
    @Published public private(set) var projects: [ScanProject] = []

    public let rootDirectory: URL
    private let indexFileURL: URL
    private let exporter = MeshExportService()

    public init(rootDirectory: URL? = nil) {
        if let customRoot = rootDirectory {
            self.rootDirectory = customRoot
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.rootDirectory = docs.appendingPathComponent("VulpesMesh/Scans", isDirectory: true)
        }
        self.indexFileURL = self.rootDirectory.appendingPathComponent("projects.json")
        ensureRootExists()
        load()
    }

    // MARK: - Directory Layout

    public func projectDirectory(for id: UUID) -> URL {
        rootDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func imagesDirectory(for id: UUID) -> URL {
        projectDirectory(for: id).appendingPathComponent("images", isDirectory: true)
    }

    public func checkpointsDirectory(for id: UUID) -> URL {
        projectDirectory(for: id).appendingPathComponent("checkpoints", isDirectory: true)
    }

    public func exportsDirectory(for id: UUID) -> URL {
        projectDirectory(for: id).appendingPathComponent("exports", isDirectory: true)
    }

    public func modelURL(for project: ScanProject) -> URL? {
        guard let fileName = project.modelFileName else { return nil }
        return projectDirectory(for: project.id).appendingPathComponent(fileName)
    }

    // MARK: - CRUD

    @discardableResult
    public func createProject(
        name: String,
        mode: CaptureMode,
        detail: ReconstructionDetail = .medium
    ) throws -> ScanProject {
        let project = ScanProject(name: name, mode: mode, detail: detail)
        let dir = projectDirectory(for: project.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: imagesDirectory(for: project.id), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: checkpointsDirectory(for: project.id), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: exportsDirectory(for: project.id), withIntermediateDirectories: true)

        projects.insert(project, at: 0)
        save()
        return project
    }

    public func update(_ project: ScanProject) {
        var updated = project
        updated.updatedAt = Date()
        if let idx = projects.firstIndex(where: { $0.id == project.id }) {
            projects[idx] = updated
        } else {
            projects.insert(updated, at: 0)
        }
        save()
    }

    public func delete(_ project: ScanProject) {
        let dir = projectDirectory(for: project.id)
        try? FileManager.default.removeItem(at: dir)
        projects.removeAll { $0.id == project.id }
        save()
    }

    /// Creates a ready-to-inspect procedural calibration scan for Simulator or quick testing.
    @discardableResult
    public func createDemoProject(name: String = "Vulpes Calibration Core") throws -> ScanProject {
        var project = try createProject(name: name, mode: .objectCapture, detail: .medium)
        let modelFile = "model.\(MeshExportService.preferredModelExtension)"
        let dest = projectDirectory(for: project.id).appendingPathComponent(modelFile)
        let stats = try exporter.createSampleMesh(at: dest)
        project.modelFileName = modelFile
        project.status = .completed
        project.imageCount = 48
        project.stats = stats
        project.notes = "Procedural calibration mesh generated for 3D viewer & export testing."
        update(project)
        return project
    }

    // MARK: - Persistence

    public func load() {
        guard FileManager.default.fileExists(atPath: indexFileURL.path) else {
            projects = []
            return
        }
        do {
            let data = try Data(contentsOf: indexFileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            projects = try decoder.decode([ScanProject].self, from: data)
                .sorted { $0.updatedAt > $1.updatedAt }
        } catch {
            projects = []
        }
    }

    public func save() {
        ensureRootExists()
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(projects)
            try data.write(to: indexFileURL, options: .atomic)
        } catch {
            // Keep in-memory state consistent even if disk write fails
        }
    }

    private func ensureRootExists() {
        try? FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
    }
}
