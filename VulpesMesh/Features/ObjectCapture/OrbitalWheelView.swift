import SwiftUI

/// Radial orbital coverage wheel that turns as the user walks around the object
/// and illuminates covered sectors as photos are captured.
public struct OrbitalWheelView: View {
    public let wheelState: OrbitalWheelState
    public let diameter: CGFloat

    public init(wheelState: OrbitalWheelState, diameter: CGFloat = 136) {
        self.wheelState = wheelState
        self.diameter = diameter
    }

    public var body: some View {
        ZStack {
            // Subtle dark backdrop ring so ticks stay legible over any scene
            Circle()
                .fill(.black.opacity(0.32))
                .frame(width: diameter + 14, height: diameter + 14)

            // Rotating radial tick ring
            ZStack {
                ForEach(0..<wheelState.sectorCount, id: \.self) { index in
                    let isCovered = wheelState.coveredSectors.contains(index)
                    let angle = Angle.degrees(Double(index) * (360.0 / Double(wheelState.sectorCount)))

                    Capsule()
                        .fill(isCovered ? Color.white : Color.white.opacity(0.28))
                        .frame(width: isCovered ? 3.2 : 2.2, height: isCovered ? 15 : 10)
                        .offset(y: -(diameter / 2 - 8))
                        .rotationEffect(angle)
                }
            }
            .rotationEffect(.degrees(-wheelState.currentAngleDegrees))
            .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.85), value: wheelState.currentAngleDegrees)

            // Fixed top indicator showing current camera heading on the wheel
            Circle()
                .fill(Color.accentColor)
                .frame(width: 7, height: 7)
                .shadow(color: Color.accentColor.opacity(0.8), radius: 4)
                .offset(y: -(diameter / 2 + 4))

            // Center pass & progress readout
            VStack(spacing: 2) {
                Text(wheelState.currentPass.shortLabel)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.accentColor)
                Text(wheelState.currentPass.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                Text("\(Int(wheelState.passProgress * 100))%")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .frame(width: diameter + 18, height: diameter + 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(wheelState.currentPass.title), \(Int(wheelState.passProgress * 100)) percent covered")
    }
}
