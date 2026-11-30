import SwiftUI

/// Browsable library of all captured 3D scans with search, mode filtering, and quick actions.
public struct ScanLibraryView: View {
    @ObservedObject var store: ProjectStore
    @State private var searchText = ""
    @State private var filterMode: CaptureMode?

    public init(store: ProjectStore) {
        self.store = store
    }

    private var filteredProjects: [ScanProject] {
        store.projects.filter { project in
            let matchesMode = filterMode == nil || project.mode == filterMode
            let matchesQuery = searchText.isEmpty ||
                project.name.localizedCaseInsensitiveContains(searchText)
            return matchesMode && matchesQuery
        }
    }

    public var body: some View {
        NavigationStack {
            Group {
                if store.projects.isEmpty {
                    emptyState
                } else {
                    List {
                        filterPickerSection
                        ForEach(filteredProjects) { project in
                            NavigationLink {
                                MeshViewerView(project: project, store: store)
                            } label: {
                                ScanRowView(project: project)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.delete(project)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("VulpesMesh")
            .searchable(text: $searchText, prompt: "Search scans")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        _ = try? store.createDemoProject()
                    } label: {
                        Label("Demo Mesh", systemImage: "cube.fill")
                    }
                }
            }
        }
    }

    private var filterPickerSection: some View {
        Picker("Mode", selection: $filterMode) {
            Text("All").tag(Optional<CaptureMode>.none)
            ForEach(CaptureMode.allCases) { mode in
                Text(mode.displayName).tag(Optional(mode))
            }
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No 3D Scans Yet", systemImage: "cube.transparent")
        } description: {
            Text("Start an Object Capture or LiDAR Room scan from the Capture tab, or generate a demo mesh to test the 3D viewer and exporter.")
        } actions: {
            Button {
                _ = try? store.createDemoProject()
            } label: {
                Label("Create Demo Calibration Mesh", systemImage: "wand.and.stars")
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

private struct ScanRowView: View {
    let project: ScanProject

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.accentColor.opacity(0.15))
                    .frame(width: 52, height: 52)
                Image(systemName: project.mode.systemImage)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(project.name)
                    .font(.headline)

                HStack(spacing: 8) {
                    Text(project.mode.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let stats = project.stats {
                        Text("· \(stats.triangleCount.formatted()) tris")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            Text(project.status.label)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    project.status.isCompleted ? Color.green.opacity(0.18) : Color.orange.opacity(0.18),
                    in: Capsule()
                )
                .foregroundStyle(project.status.isCompleted ? .green : .orange)
        }
        .padding(.vertical, 4)
    }
}
