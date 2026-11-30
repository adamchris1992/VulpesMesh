import SwiftUI

/// Inspector, transform editor, and multi-format 3D exporter sheet.
public struct MeshInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding public var project: ScanProject
    @ObservedObject public var store: ProjectStore

    @State private var exportOptions = ExportOptions()
    @State private var exportedURL: URL?
    @State private var exportError: String?
    @State private var isExporting = false

    private let exporter = MeshExportService()

    public init(project: Binding<ScanProject>, store: ProjectStore) {
        self._project = project
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                statsSection
                transformSection
                exportSection
            }
            .navigationTitle("Inspector & Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        store.update(project)
                        dismiss()
                    }
                }
            }
            .alert("Export Error", isPresented: .constant(exportError != nil)) {
                Button("OK") { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
        }
    }

    @ViewBuilder
    private var statsSection: some View {
        Section("Mesh Telemetry") {
            LabeledContent("Mode", value: project.mode.displayName)
            LabeledContent("Detail", value: project.detail.displayName)
            if let stats = project.stats {
                LabeledContent("Vertices", value: stats.vertexCount.formatted())
                LabeledContent("Triangles", value: stats.triangleCount.formatted())
                LabeledContent("Dimensions", value: stats.formattedDimensions)
                LabeledContent("File Size", value: stats.formattedFileSize)
            }
        }
    }

    private var transformSection: some View {
        Section("Non-Destructive Transform") {
            VStack(alignment: .leading) {
                HStack {
                    Text("Scale")
                    Spacer()
                    Text(String(format: "%.2fx", project.transform.scaleFactor))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: $project.transform.scaleFactor, in: 0.1...5.0, step: 0.05)
            }

            VStack(alignment: .leading) {
                HStack {
                    Text("Y-Axis Rotation")
                    Spacer()
                    Text("\(Int(project.transform.rotationEulerDegrees.y))°")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(value: $project.transform.rotationEulerDegrees.y, in: -180...180, step: 5)
            }

            if !project.transform.isIdentity {
                Button("Reset Transform", role: .destructive) {
                    project.transform = ScanTransform()
                }
            }
        }
    }

    private var exportSection: some View {
        Section("Export 3D Asset") {
            Picker("Format", selection: $exportOptions.format) {
                ForEach(ExportFormat.allCases) { format in
                    Text(format.displayName).tag(format)
                }
            }

            Picker("Units", selection: $exportOptions.unit) {
                ForEach(ExportUnit.allCases) { unit in
                    Text(unit.displayName).tag(unit)
                }
            }

            Picker("Up Axis", selection: $exportOptions.upAxis) {
                ForEach(UpAxis.allCases) { axis in
                    Text(axis.displayName).tag(axis)
                }
            }

            Toggle("Apply Scale & Rotation", isOn: $exportOptions.applyUserTransform)

            Button {
                runExport()
            } label: {
                if isExporting {
                    ProgressView()
                } else {
                    Label("Generate \(exportOptions.format.fileExtension.uppercased())", systemImage: "square.and.arrow.up")
                }
            }
            .disabled(isExporting || store.modelURL(for: project) == nil)

            if let url = exportedURL {
                ShareLink(item: url) {
                    Label("Share \(url.lastPathComponent)", systemImage: "paperplane.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    private func runExport() {
        guard let sourceURL = store.modelURL(for: project) else { return }
        isExporting = true
        exportedURL = nil

        let sanitizedName = project.name
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "/", with: "-")
        let destURL = store.exportsDirectory(for: project.id)
            .appendingPathComponent("\(sanitizedName).\(exportOptions.format.fileExtension)")

        do {
            let result = try exporter.export(
                sourceURL: sourceURL,
                to: destURL,
                options: exportOptions,
                transform: project.transform
            )
            exportedURL = result
        } catch {
            exportError = error.localizedDescription
        }
        isExporting = false
    }
}
