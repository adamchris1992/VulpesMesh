import SwiftUI

/// Root tab navigation for VulpesMesh.
public struct MainTabView: View {
    @StateObject private var store = ProjectStore()
    @StateObject private var capabilityService = DeviceCapabilityService()

    public init() {}

    public var body: some View {
        TabView {
            ScanLibraryView(store: store)
                .tabItem {
                    Label("Library", systemImage: "square.grid.2x2")
                }

            CaptureHubView(store: store, capabilityService: capabilityService)
                .tabItem {
                    Label("Capture", systemImage: "camera.viewfinder")
                }
        }
        .preferredColorScheme(.dark)
    }
}
