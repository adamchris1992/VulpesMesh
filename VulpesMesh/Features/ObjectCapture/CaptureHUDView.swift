import SwiftUI

/// Compact telemetry HUD shown during Object Capture and LiDAR Room scanning.
public struct CaptureHUDView: View {
    public let metrics: CaptureQualityMetrics
    public let feedbackMessage: String
    public let passNumber: Int?

    public init(
        metrics: CaptureQualityMetrics,
        feedbackMessage: String,
        passNumber: Int? = nil
    ) {
        self.metrics = metrics
        self.feedbackMessage = feedbackMessage
        self.passNumber = passNumber
    }

    public var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                telemetryPill(
                    icon: "camera.aperture",
                    label: "\(metrics.capturedShots)/\(metrics.recommendedMinShots)",
                    tint: metrics.capturedShots >= metrics.recommendedMinShots ? .green : .orange
                )

                telemetryPill(
                    icon: "sparkles",
                    label: metrics.sharpnessLevel.label,
                    tint: color(for: metrics.sharpnessLevel)
                )

                telemetryPill(
                    icon: "thermometer.medium",
                    label: metrics.thermalLevel.displayName,
                    tint: metrics.thermalLevel == .nominal ? .green : .yellow
                )

                if let pass = passNumber {
                    telemetryPill(
                        icon: "arrow.triangle.2.circlepath",
                        label: "Pass \(pass)",
                        tint: .blue
                    )
                }
            }

            if !feedbackMessage.isEmpty {
                Text(feedbackMessage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .padding(.horizontal)
    }

    private func telemetryPill(icon: String, label: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(label)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.black.opacity(0.55), in: Capsule())
    }

    private func color(for level: QualityLevel) -> Color {
        switch level {
        case .optimal: return .green
        case .acceptable: return .yellow
        case .warning: return .red
        }
    }
}
