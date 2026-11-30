import SwiftUI

/// Full-screen 3D model viewer with shading modes, AR Quick Look, and Inspector/Export sheet.
public struct MeshViewerView: View {
    @State private var project: ScanProject
    @ObservedObject private var store: ProjectStore

    @State private var shadingMode: ViewportShadingMode = .textured
    @State private var showInspector = false
    @State private var showARQuickLook = false

    public init(project: ScanProject, store: ProjectStore) {
        self._project = State(initialValue: project)
        self.store = store
    }

    public var body: some View {
        ZStack {
            if let modelURL = store.modelURL(for: project) {
                SceneViewportView(
                    modelURL: modelURL,
                    shadingMode: shadingMode,
                    transform: project.transform
                )
                .ignoresSafeArea(edges: .bottom)
            } else {
                ContentUnavailableView(
                    "Model File Missing",
                    systemImage: "cube.transparent",
                    description: Text("This scan has not completed reconstruction yet.")
                )
            }

            VStack {
                Spacer()
                bottomToolbar
            }
            .padding(.bottom, 16)
        }
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if store.modelURL(for: project) != nil {
                    Button {
                        showARQuickLook = true
                    } label: {
                        Image(systemName: "arkit")
                    }
                }

                Button {
                    showInspector = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
            }
        }
        .sheet(isPresented: $showInspector) {
            MeshInspectorSheet(project: $project, store: store)
        }
        .sheet(isPresented: $showARQuickLook) {
            if let url = store.modelURL(for: project) {
                ARQuickLookView(url: url)
                    .ignoresSafeArea()
            }
        }
    }

    private var bottomToolbar: some View {
        HStack(spacing: 10) {
            Picker("Shading", selection: $shadingMode) {
                ForEach(ViewportShadingMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)
            .padding(6)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal)
    }
}
