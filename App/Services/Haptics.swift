import UIKit

/// Тактильная отдача. В тестах (XCTest) — no-op.
enum Haptics {

    private static var isDisabled: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    static func selection() {
        guard !isDisabled else { return }
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }

    static func impact() {
        impact(style: .medium)
    }

    static func success() {
        notification(.success)
    }

    static func warning() {
        notification(.warning)
    }

    // MARK: - Private

    private static func impact(style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard !isDisabled else { return }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    private static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard !isDisabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }
}
