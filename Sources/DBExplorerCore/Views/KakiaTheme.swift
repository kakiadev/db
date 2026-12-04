import SwiftUI

public enum KakiaTheme {
    public static let obsidianDark = Color(red: 0.06, green: 0.07, blue: 0.09)
    public static let slateSurface = Color(red: 0.10, green: 0.12, blue: 0.15)
    public static let cyanAccent = Color(red: 0.0, green: 0.88, blue: 0.98)
    public static let tealGlow = Color(red: 0.08, green: 0.72, blue: 0.84)
    public static let emeraldActive = Color(red: 0.16, green: 0.85, blue: 0.55)
    public static let amberWarning = Color(red: 0.96, green: 0.62, blue: 0.12)
    public static let rubyRed = Color(red: 0.95, green: 0.28, blue: 0.35)
    public static let subtleBorder = Color.white.opacity(0.08)
    public static let headerBg = Color(NSColor.controlBackgroundColor)
}

public struct KakiaBrandLogo: View {
    public var size: CGFloat = 24

    public init(size: CGFloat = 24) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(
                    LinearGradient(
                        gradient: Gradient(colors: [Color(red: 0.12, green: 0.15, blue: 0.20), Color(red: 0.05, green: 0.07, blue: 0.10)]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.22)
                        .stroke(KakiaTheme.cyanAccent.opacity(0.5), lineWidth: 1)
                )
                .shadow(color: KakiaTheme.cyanAccent.opacity(0.3), radius: size * 0.2, x: 0, y: 0)

            Image(systemName: "square.stack.3d.down.right.fill")
                .font(.system(size: size * 0.52, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        gradient: Gradient(colors: [KakiaTheme.cyanAccent, KakiaTheme.tealGlow]),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
        .frame(width: size, height: size)
    }
}
