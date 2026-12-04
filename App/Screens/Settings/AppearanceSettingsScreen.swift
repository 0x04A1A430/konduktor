import SwiftUI
import UIKit

// MARK: - Screen

/// Подэкран оформления: тема, акцент (включая свой цвет), стекло, язык,
/// крупный таймер и уменьшенная анимация.
struct AppearanceSettingsScreen: View {
    @Environment(\.colorScheme) private var colorScheme

    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue
    @AppStorage(StorageKey.accentColor) private var accentRaw = Theme.AccentChoice.amber.rawValue
    @AppStorage(StorageKey.glassEnabled) private var glassEnabled = true
    @AppStorage(StorageKey.language) private var languageRaw = AppLanguage.system.rawValue
    @AppStorage(StorageKey.bigTimer) private var bigTimer = false
    @AppStorage(StorageKey.reduceAnimations) private var reduceAnimations = false
    @AppStorage(StorageKey.liveActivityEnabled) private var liveActivityEnabled = true
    @AppStorage(StorageKey.islandEnabled) private var islandEnabled = true

    @State private var isShowingLanguageAlert = false
    @State private var isShowingColorPicker = false
    @State private var customColor: Color = .orange
    @State private var draftColor: Color = .orange

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                SettingsGroup("Внешний вид") {
                    appearanceRows
                } footer: {
                    Text("Тема применяется ко всему приложению.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Внешний вид")
        .navigationBarTitleDisplayMode(.inline)
        .appNavBarBackground()
        .onAppear(perform: loadCustomColor)
        .alert("Язык применится после перезапуска", isPresented: $isShowingLanguageAlert) {
            Button("Понятно", role: .cancel) { }
        }
        .sheet(isPresented: $isShowingColorPicker) {
            customColorSheet
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private var appearanceRows: some View {
        SettingsControlBlock(symbol: "circle.lefthalf.filled", title: "Тема оформления") {
            SegmentedBar(
                items: Theme.Appearance.allCases,
                selection: appearanceBinding,
                floating: true,
                title: { $0.title }
            )
        }

        SettingsSeparator()

        SettingsControlBlock(symbol: "paintpalette", title: "Акцент") {
            accentPalette

            Text("Свой цвет перекрашивает интерфейс, виджеты и остров; иконка становится серой.")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }

        SettingsSeparator()

        glassRow

        SettingsSeparator()

        SettingsControlBlock(symbol: "globe", title: "Язык") {
            SegmentedBar(
                items: AppLanguage.allCases,
                selection: languageBinding,
                floating: true,
                title: { $0.title }
            )
        }

        SettingsSeparator()

        SettingsToggleRow(
            symbol: "rectangle.on.rectangle",
            title: "Live Activity",
            isOn: $liveActivityEnabled
        )

        SettingsSeparator()

        SettingsToggleRow(
            symbol: "platter.filled.top.iphone",
            title: "Остров вверху экрана",
            isOn: $islandEnabled
        )

        // Второй кусок — отдельным Group: у ViewBuilder лимит десять детей.
        Group {
            SettingsToggleRow(
                symbol: "textformat.size.larger",
                title: "Крупный таймер",
                isOn: $bigTimer
            )

            SettingsSeparator()

            SettingsToggleRow(
                symbol: "sparkles",
                title: "Меньше анимаций",
                isOn: $reduceAnimations
            )
        }
    }

    private var appearanceBinding: Binding<Theme.Appearance> {
        Binding(
            get: { Theme.Appearance(rawValue: appearanceRaw) ?? .system },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    /// Язык пишется в `AppleLanguages` и применяется при следующем запуске.
    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage(rawValue: languageRaw) ?? .system },
            set: { next in
                guard next.rawValue != languageRaw else { return }
                next.apply()
                languageRaw = next.rawValue
                if AppLanguage.needsRestartHint {
                    isShowingLanguageAlert = true
                }
            }
        )
    }

    // MARK: - Accent

    /// Шесть фиксированных палитр и седьмой кружок «Свой цвет».
    private var accentPalette: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(fixedChoices, id: \.self) { choice in
                    swatch(choice)
                }

                customSwatch
            }
        }
        .animation(.easeInOut(duration: SettingsMetrics.swatchAnimation), value: accentRaw)
    }

    private var fixedChoices: [Theme.AccentChoice] {
        Theme.AccentChoice.allCases.filter { $0 != .custom }
    }

    private var isCustomSelected: Bool {
        accentRaw == Theme.AccentChoice.custom.rawValue
    }

    private func swatch(_ choice: Theme.AccentChoice) -> some View {
        let isSelected = choice.rawValue == accentRaw
        let fill = choice.color(for: colorScheme)
        let ink = choice.ink(for: colorScheme)

        return Button {
            guard !isSelected else { return }
            Haptics.selection()
            accentRaw = choice.rawValue
            AppIconChanger.apply(choice)
        } label: {
            ZStack {
                Circle()
                    .fill(fill)

                if isSelected {
                    Circle()
                        .strokeBorder(Theme.Color.textPrimary, lineWidth: SettingsMetrics.swatchRing)

                    Image(systemName: "checkmark")
                        .font(.system(size: SettingsMetrics.swatchCheck, weight: .bold))
                        .foregroundStyle(ink)
                }
            }
            .frame(width: SettingsMetrics.swatchSize, height: SettingsMetrics.swatchSize)
            .frame(width: SettingsMetrics.swatchTarget, height: SettingsMetrics.swatchTarget)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(choice.title)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Свой цвет: заливка — текущий выбор, кольцо — радужное.
    private var customSwatch: some View {
        Button {
            Haptics.selection()
            draftColor = customColor
            isShowingColorPicker = true
        } label: {
            ZStack {
                Circle()
                    .fill(customColor)

                Circle()
                    .strokeBorder(rainbow, lineWidth: SettingsMetrics.swatchRing + 1)

                if isCustomSelected {
                    Circle()
                        .strokeBorder(Theme.Color.textPrimary, lineWidth: SettingsMetrics.swatchRing)

                    Image(systemName: "checkmark")
                        .font(.system(size: SettingsMetrics.swatchCheck, weight: .bold))
                        .foregroundStyle(Self.ink(on: customColor))
                }
            }
            .frame(width: SettingsMetrics.swatchSize, height: SettingsMetrics.swatchSize)
            .frame(width: SettingsMetrics.swatchTarget, height: SettingsMetrics.swatchTarget)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Свой цвет"))
        .accessibilityAddTraits(isCustomSelected ? .isSelected : [])
    }

    private var rainbow: AngularGradient {
        AngularGradient(
            colors: [.red, .orange, .yellow, .green, .teal, .blue, .purple, .red],
            center: .center
        )
    }

    // MARK: - Custom color sheet

    /// Компактная шторка своего цвета: превью с HEX, системный пикер,
    /// восемь быстрых оттенков и подсказка про иконку.
    /// Цвет применяется сразу — «Готово» только закрывает шторку.
    @ViewBuilder
    private var customColorSheet: some View {
        if #available(iOS 16.4, *) {
            customColorContent
                .presentationBackground(Theme.Color.sheet)
                .presentationCornerRadius(Theme.Radius.sheet)
        } else {
            customColorContent
        }
    }

    private var customColorContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            previewRow

            ColorPicker("Цвет", selection: $draftColor, supportsOpacity: false)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(.top, Theme.Space.xl)

            quickSwatches
                .padding(.top, Theme.Space.xl)

            Text("Иконка станет серой.")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.xl)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.xxl)
        .padding(.top, Theme.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Color.sheet)
        .safeAreaInset(edge: .bottom, spacing: 0) { doneBar }
        .onChangeCompat(of: draftColor) { newValue in
            applyCustom(newValue)
        }
        .presentationDetents([.height(CustomColorMetrics.sheetHeight)])
        .presentationDragIndicator(.visible)
    }

    /// Крупное превью выбранного цвета и его HEX справа.
    private var previewRow: some View {
        HStack(spacing: Theme.Space.xl) {
            Circle()
                .fill(draftColor)
                .frame(width: CustomColorMetrics.preview, height: CustomColorMetrics.preview)
                .overlay(
                    Circle().strokeBorder(Theme.Color.border, lineWidth: 1)
                )
                .accessibilityHidden(true)

            Spacer(minLength: Theme.Space.s)

            Text(Self.hex(from: draftColor))
                .font(CustomColorMetrics.hexFont)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    /// Восемь оттенков в ряд: касание сразу применяет цвет.
    private var quickSwatches: some View {
        HStack(spacing: 0) {
            ForEach(CustomColorMetrics.presets, id: \.self) { hex in
                quickSwatch(hex)
            }
        }
    }

    private func quickSwatch(_ hex: String) -> some View {
        let color = Theme.AccentChoice.color(fromHex: hex) ?? Theme.Color.accent
        let isCurrent = Self.hex(from: draftColor) == hex

        return Button {
            guard !isCurrent else { return }
            Haptics.selection()
            draftColor = color
        } label: {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(
                        width: CustomColorMetrics.quickSwatch,
                        height: CustomColorMetrics.quickSwatch
                    )

                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(CustomColorMetrics.checkFont)
                        .foregroundStyle(Self.ink(on: color))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: CustomColorMetrics.quickTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(hex))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// Кнопка закреплена снизу: цвет уже применён, она только закрывает шторку.
    private var doneBar: some View {
        Button("Готово") {
            isShowingColorPicker = false
        }
        .buttonStyle(PrimaryButton())
        .padding(.horizontal, Theme.Space.xxl)
        .padding(.vertical, Theme.Space.l)
        .background(Theme.Color.sheet.ignoresSafeArea(edges: .bottom))
    }

    /// Цвет применяется сразу: HEX в хранилище, затем raw = "custom" —
    /// наблюдатель акцента переносит выбор в App Group и перерисовывает дерево.
    private func applyCustom(_ color: Color) {
        let hex = Self.hex(from: color)
        customColor = color
        guard hex != Theme.AccentChoice.customHex || !isCustomSelected else { return }
        Theme.AccentChoice.customHex = hex
        accentRaw = Theme.AccentChoice.custom.rawValue
        AppIconChanger.apply(.custom)
    }

    private func loadCustomColor() {
        customColor = Theme.AccentChoice.color(fromHex: Theme.AccentChoice.customHex) ?? .orange
        draftColor = customColor
    }

    // MARK: - Glass

    /// «Стекло»: работает только на iOS 26, ниже строка тихая и выключена.
    private var glassRow: some View {
        HStack(spacing: SettingsMetrics.iconGap) {
            Image(systemName: "drop.halffull")
                .font(.system(size: SettingsMetrics.iconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: SettingsMetrics.iconSize)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Стекло")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)

                Text(glassCaption)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(2)
            }

            Spacer(minLength: Theme.Space.s)

            Toggle("Стекло", isOn: $glassEnabled)
                .labelsHidden()
                .tint(Theme.Color.accent)
                .disabled(!isGlassSupported)
        }
        .padding(.horizontal, Theme.Space.card)
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, minHeight: Theme.Metric.settingsRow, alignment: .leading)
        .opacity(isGlassSupported ? 1 : SettingsMetrics.disabledOpacity)
        .allowsHitTesting(isGlassSupported)
    }

    private var isGlassSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    private var glassCaption: LocalizedStringKey {
        if #available(iOS 26.0, *) { return "Liquid Glass на iOS 26" }
        return "Доступно на iOS 26"
    }

    // MARK: - Color hex

    /// `#RRGGBB` из пикера; нормализацию делает сеттер `customHex`.
    private static func hex(from color: Color) -> String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return Theme.AccentChoice.customHex
        }
        let r = Int((min(max(red, 0), 1) * 255).rounded())
        let g = Int((min(max(green, 0), 1) * 255).rounded())
        let b = Int((min(max(blue, 0), 1) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Чёрная или белая галочка на заливке: порог относительной яркости 0.179
    /// (контраст 4.5:1), как у `AccentChoice.ink(for:)` для фиксированных палитр.
    private static func ink(on color: Color) -> Color {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return .white
        }
        func linear(_ channel: CGFloat) -> CGFloat {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        return luminance > 0.179 ? .black : .white
    }
}

// MARK: - Metrics

/// Шторка своего цвета: превью 56, быстрые оттенки 32 в общей строке 44.
private enum CustomColorMetrics {
    static let preview: CGFloat = 56
    static let quickSwatch: CGFloat = 32
    static let quickTarget: CGFloat = 44
    /// Высота шторки: превью, пикер, ряд оттенков, подсказка и «Готово».
    static let sheetHeight: CGFloat = 320
    /// Мелкий моноширинный HEX под превью.
    static let hexFont = Font.system(size: 15, weight: .medium).monospacedDigit()
    static let checkFont = Font.system(size: 12, weight: .bold)
    /// Восемь готовых оттенков под рукой.
    static let presets = [
        "#E3B267", "#ADA3DC", "#7EC8C0", "#E08CA0",
        "#8FB3E8", "#8FC49B", "#F2A33C", "#D9634E"
    ]
}
