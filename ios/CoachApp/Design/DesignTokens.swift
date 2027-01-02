import SwiftUI
import UIKit

enum CoachTheme {
    // Palette — Operate-mode gym instrument (OLED obsidian + single volt primary)
    static let canvas = Color(hex: 0x0A0B0E)
    static let surface = Color(hex: 0x13161C)
    static let well = Color(hex: 0x1B1F27)
    static let hairline = Color.white.opacity(0.09)
    static let hairlineStrong = Color.white.opacity(0.16)

    static let ink = Color(hex: 0xF4F5F7)
    static let inkMuted = Color(hex: 0x9AA0AE)
    static let inkSubtle = Color(hex: 0x6E7485)

    static let volt = Color(hex: 0xC8F542)
    static let onVolt = Color(hex: 0x0A0B0E)
    static let restCyan = Color(hex: 0x38BDF8)
    static let alertCoral = Color(hex: 0xFB7185)
    static let queueAmber = Color(hex: 0xF59E0B)

    // Corner radii hierarchy
    static let cardRadius: CGFloat = 22
    static let controlRadius: CGFloat = 12
    static let chipRadius: CGFloat = 8

    // Spacing scale
    static let spaceXS: CGFloat = 4
    static let spaceSM: CGFloat = 8
    static let spaceMD: CGFloat = 12
    static let spaceLG: CGFloat = 16
    static let spaceXL: CGFloat = 24
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

enum CoachHaptics {
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

struct InstrumentPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct CoachPrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .bold))
                }
            }
            .foregroundStyle(CoachTheme.onVolt)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(CoachTheme.volt)
            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.controlRadius, style: .continuous))
        }
        .buttonStyle(InstrumentPressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1.0)
    }
}

struct StatusChip: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(tint.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous)
                    .strokeBorder(tint.opacity(0.32), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: CoachTheme.chipRadius, style: .continuous))
    }
}
