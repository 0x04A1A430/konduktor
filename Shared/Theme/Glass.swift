import Foundation
import SwiftUI

/// Единственный слой совместимости: весь код новее iOS 16 живёт здесь.
enum Platform {
    /// Стекло доступно системе и не выключено тумблером «Стекло» в настройках.
    static var isGlass: Bool {
        if #available(iOS 26.0, *) { return glassToggle }
        return false
    }

    /// То же, что `isGlass`: явное имя для вызовов внутри `GlassSurfaceModifier`.
    static var glassAllowed: Bool { isGlass }

    /// Пользовательский тумблер стекла: `display.glass`, по умолчанию включён.
    /// Читается из App Group, чтобы виджет видел тот же выбор.
    static var glassToggle: Bool {
        SharedDefaultsKey.bool(forKey: SharedDefaultsKey.glassEnabled, default: true)
    }

    static var isIOS16_4: Bool {
        if #available(iOS 16.4, *) { return true }
        return false
    }
}

// MARK: - Glass surface

private struct GlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), Platform.glassAllowed {
            content.modifier(GlassEffectModifier(shape: shape, tint: tint, interactive: interactive))
        } else if reduceTransparency {
            content
                .background(shape.fill(Theme.Color.surface2))
                .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: 1))
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(shape.fill(tint?.opacity(0.18) ?? .clear))
                .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: 1))
        }
    }
}

@available(iOS 26.0, *)
private struct GlassEffectModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        let glass: Glass = {
            var g = Glass.regular
            if let tint { g = g.tint(tint) }
            if interactive { g = g.interactive() }
            return g
        }()
        content.glassEffect(glass, in: shape)
    }
}

extension View {
    func glassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(GlassSurfaceModifier(shape: shape, tint: tint, interactive: interactive))
    }
}

// MARK: - Container

struct GlassGroup<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26.0, *), Platform.glassAllowed {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

// MARK: - Sheet

extension View {
    func sheetBackground() -> some View {
        modifier(SheetBackgroundModifier())
    }
}

private struct SheetBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content
                .presentationBackground(Theme.Color.sheet)
                .presentationCornerRadius(28)
        } else {
            content.background(Theme.Color.sheet.ignoresSafeArea())
        }
    }
}

// MARK: - Toolbars

extension View {
    /// Таб-бар: на iOS 26 системное стекло, ниже — материал.
    func appTabBarBackground() -> some View {
        if #available(iOS 26.0, *) {
            return AnyView(self)
        } else {
            return AnyView(
                self
                    .toolbarBackground(.ultraThinMaterial, for: .tabBar)
                    .toolbarBackground(.visible, for: .tabBar)
            )
        }
    }

    /// Nav bar: на iOS 26 системное стекло, ниже — прозрачный, чтобы был виден градиент.
    func appNavBarBackground() -> some View {
        if #available(iOS 26.0, *) {
            return AnyView(self)
        } else {
            return AnyView(self.toolbarBackground(.hidden, for: .navigationBar))
        }
    }
}
