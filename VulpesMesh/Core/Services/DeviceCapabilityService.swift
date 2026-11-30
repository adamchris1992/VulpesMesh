import ARKit
import Foundation
import RealityKit
import SwiftUI

/// Hardware and OS capability snapshot for photogrammetry and LiDAR scanning.
public struct DeviceCapabilities: Equatable, Sendable {
    public let supportsObjectCapture: Bool
    public let supportsPhotogrammetry: Bool
    public let supportsLiDARSceneMesh: Bool
    public let availableStorageBytes: Int64
    public let thermalStatus: ThermalStatus

    public var formattedAvailableStorage: String {
        ByteCountFormatter.string(fromByteCount: availableStorageBytes, countStyle: .file)
    }

    public var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }
}

/// Queries device hardware support (LiDAR, ObjectCapture, Photogrammetry) and thermal/storage headroom.
@MainActor
public final class DeviceCapabilityService: ObservableObject {
    @Published public private(set) var capabilities: DeviceCapabilities

    private var thermalObserver: NSObjectProtocol?

    public init() {
        self.capabilities = Self.probe()
        self.thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    deinit {
        if let observer = thermalObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func refresh() {
        capabilities = Self.probe()
    }

    public static func probe() -> DeviceCapabilities {
        #if targetEnvironment(simulator)
        let objectCaptureSupported = false
        let photogrammetrySupported = false
        let lidarSupported = false
        #else
        let objectCaptureSupported = ObjectCaptureSession.isSupported
        let photogrammetrySupported = PhotogrammetrySession.isSupported
        let lidarSupported = ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
        #endif

        let storageBytes = availableDiskSpaceBytes()
        let thermal = ThermalStatus(ProcessInfo.processInfo.thermalState)

        return DeviceCapabilities(
            supportsObjectCapture: objectCaptureSupported,
            supportsPhotogrammetry: photogrammetrySupported,
            supportsLiDARSceneMesh: lidarSupported,
            availableStorageBytes: storageBytes,
            thermalStatus: thermal
        )
    }

    private static func availableDiskSpaceBytes() -> Int64 {
        let homeURL = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? homeURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }
}
