import SwiftUI

// MARK: - Hex

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

// MARK: - Theme

enum Theme {

    enum Color {
        static let bgTop = SwiftUI.Color(hex: 0x181C25)
        static let bgBottom = SwiftUI.Color(hex: 0x11141B)

        static let glowAccent = SwiftUI.Color(hex: 0xF2B25C, opacity: 0.08)
        static let glowBlue = SwiftUI.Color(hex: 0x5B7CFA, opacity: 0.08)

        static let surface = SwiftUI.Color(hex: 0x1E232E)
        static let surface2 = SwiftUI.Color(hex: 0x272D3A)
        static let surface3 = SwiftUI.Color(hex: 0x323949)
        static let sheet = SwiftUI.Color(hex: 0x1A1E28)

        static let stroke = SwiftUI.Color(hex: 0xFFFFFF, opacity: 0.08)
        static let separator = SwiftUI.Color(hex: 0xFFFFFF, opacity: 0.07)

        static let textPrimary = SwiftUI.Color(hex: 0xEEF0F5)
        static let textSecondary = SwiftUI.Color(hex: 0xA3AABB)
        static let textTertiary = SwiftUI.Color(hex: 0x6E7688)

        static let accent = SwiftUI.Color(hex: 0xF2B25C)
        static let accentSoft = SwiftUI.Color(hex: 0xF2B25C, opacity: 0.16)
        static let onAccent = SwiftUI.Color(hex: 0x231703)

        static let ok = SwiftUI.Color(hex: 0x5FD39A)
        static let okSoft = SwiftUI.Color(hex: 0x5FD39A, opacity: 0.16)
        static let late = SwiftUI.Color(hex: 0xFF7A7A)
        static let lateSoft = SwiftUI.Color(hex: 0xFF7A7A, opacity: 0.16)
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        static let screen: CGFloat = 20
    }

    enum Radius {
        static let card: CGFloat = 20
        static let hero: CGFloat = 28
        static let inner: CGFloat = 14
        static let button: CGFloat = 18
        static let chip: CGFloat = 999
    }

    enum Typo {
        static let hero = Font.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit()
        static let largeTitle = Font.system(size: 34, weight: .bold)
        static let title = Font.system(size: 22, weight: .semibold)
        static let headline = Font.system(size: 17, weight: .semibold)
        static let body = Font.system(size: 17, weight: .regular)
        static let subhead = Font.system(size: 15, weight: .regular)
        static let footnote = Font.system(size: 13, weight: .regular)
        static let caption = Font.system(size: 12, weight: .semibold)
        static let time = Font.system(size: 15, weight: .semibold).monospacedDigit()
    }
}

// MARK: - Background

struct ScreenBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.Color.bgTop, Theme.Color.bgBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            glow(Theme.Color.glowAccent)
                .offset(x: 150, y: -300)
            glow(Theme.Color.glowBlue)
                .offset(x: -150, y: 320)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func glow(_ color: Color) -> some View {
        RadialGradient(
            stops: [
                .init(color: color, location: 0),
                .init(color: color.opacity(0.4), location: 0.5),
                .init(color: color.opacity(0), location: 1),
            ],
            center: .center,
            startRadius: 0,
            endRadius: 240
        )
        .frame(width: 480, height: 480)
    }
}

// MARK: - Modifiers

extension View {
    func screenBackground() -> some View {
        background(ScreenBackground())
    }

    func cardStyle(elevated: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return self
            .padding(Theme.Space.l)
            .background(shape.fill(Theme.Color.surface))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: 1))
            .shadow(
                color: elevated ? .black.opacity(0.35) : .clear,
                radius: elevated ? 24 : 0,
                x: 0,
                y: elevated ? 10 : 0
            )
    }

    func sectionHeader() -> some View {
        self
            .font(Theme.Typo.caption)
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(Theme.Color.textTertiary)
            .padding(.top, Theme.Space.xxl)
            .padding(.bottom, Theme.Space.s)
            .padding(.leading, Theme.Space.xs)
    }
}
