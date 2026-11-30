import SwiftUI

/// Launchpad for starting Object Capture or LiDAR Room scans with live hardware readiness checks.
public struct CaptureHubView: View {
    @ObservedObject var store: ProjectStore
    @ObservedObject var capabilityService: DeviceCapabilityService

    @State private var activeCaptureSheet: CaptureMode?

    public init(store: ProjectStore, capabilityService: DeviceCapabilityService) {
        self.store = store
        self.capabilityService = capabilityService
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    captureCard(
                        mode: .objectCapture,
                        title: "Guided Object Capture",
                        subtitle: "Multi-pass AR bounding box, auto-shutter, and on-device PBR photogrammetry.",
                        badge: capabilityService.capabilities.supportsObjectCapture ? "LiDAR Ready" : "Device Required",
                        badgeColor: capabilityService.capabilities.supportsObjectCapture ? .green : .orange
                    )

                    captureCard(
                        mode: .lidarRoom,
                        title: "LiDAR Room & Environment",
                        subtitle: "Real-time ARKit SceneReconstruction with semantic surface classification.",
                        badge: capabilityService.capabilities.supportsLiDARSceneMesh ? "LiDAR Ready" : "Device Required",
                        badgeColor: capabilityService.capabilities.supportsLiDARSceneMesh ? .green : .orange
                    )

                    hardwareSummaryCard
                }
                .padding()
            }
            .navigationTitle("Capture")
            .onAppear {
                capabilityService.refresh()
            }
            .fullScreenCover(item: $activeCaptureSheet) { mode in
                switch mode {
                case .objectCapture:
                    ObjectCaptureFlowView(store: store)
                case .lidarRoom:
                    LiDARRoomScanView(store: store)
                }
            }
        }
    }

    private func captureCard(
        mode: CaptureMode,
        title: String,
        subtitle: String,
        badge: String,
        badgeColor: Color
    ) -> some View {
        Button {
            activeCaptureSheet = mode
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: mode.systemImage)
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Text(badge)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(badgeColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(badgeColor)
                }

                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var hardwareSummaryCard: some View {
        let caps = capabilityService.capabilities
        return VStack(alignment: .leading, spacing: 10) {
            Text("Device Telemetry")
                .font(.headline)

            LabeledContent("PhotogrammetrySession", value: caps.supportsPhotogrammetry ? "Supported" : "Unavailable")
            LabeledContent("LiDAR Scene Mesh", value: caps.supportsLiDARSceneMesh ? "Supported" : "Unavailable")
            LabeledContent("Thermal State", value: caps.thermalStatus.displayName)
            LabeledContent("Available Storage", value: caps.formattedAvailableStorage)
        }
        .font(.subheadline)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
