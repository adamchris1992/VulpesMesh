# VulpesMesh

Native iOS 17+ photogrammetry and LiDAR 3D scanning app built with SwiftUI, RealityKit (`ObjectCaptureSession` & `PhotogrammetrySession`), ARKit (`SceneReconstruction`), SceneKit, and ModelIO.

## Features
- **Guided Object Capture**: AR bounding-box detection, multi-pass flip capture, live sharpness/exposure/thermal telemetry HUD, and on-device `PhotogrammetrySession` reconstruction (`Preview`, `Reduced`, `Medium`, `Full`, `Raw`).
- **LiDAR Room & Environment Scan**: Real-time `ARMeshAnchor` capture with semantic surface classification and live wireframe overlay, baked into exportable 3D meshes.
- **3D Viewer & Mesh Inspector**: Interactive SceneKit viewport (`Textured`, `Wireframe`, `Clay`), native **AR Quick Look** preview, non-destructive scale/rotation transforms, and multi-format export (**USDZ**, **OBJ**, **PLY**, **STL**) with unit conversion (`m`, `cm`, `mm`, `in`) and `Y-Up` / `Z-Up` axis support.
- **Demo Calibration Mesh**: Built-in procedural mesh generator for testing the 3D viewer and export pipeline in Xcode Simulator or on non-LiDAR devices.

## Building via GitHub Actions (No Mac Required)
Push this repository to GitHub. The workflow in `.github/workflows/ios-ci.yml` automatically:
1. Installs `xcodegen` on `macos-15`.
2. Generates `VulpesMesh.xcodeproj` from `project.yml`.
3. Builds and runs `VulpesMeshTests` on an iOS Simulator.
4. Verifies an unsigned `generic/platform=iOS` device build.
