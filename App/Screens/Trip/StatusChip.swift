import SwiftUI
import Core

/// Статус рейса: «По графику» / «Опаздывает +12 мин» / «Впереди −3 мин».
/// Чип v4: высота 22, радиус 6, заливка тоном 12 %, 11 semibold, символ 9.
/// Тап открывает шторку задержки (обработчик приходит снаружи).
struct StatusChip: View {
    let delayMinutes: Int
    let onTap: () -> Void

    init(delayMinutes: Int, onTap: @escaping () -> Void) {
        self.delayMinutes = delayMinutes
        self.onTap = onTap
    }

    private var tone: ChipTone {
        if delayMinutes == 0 { return .ok }
        return delayMinutes > 0 ? .late : .accent
    }

    private var symbol: String {
        if delayMinutes == 0 { return "checkmark" }
        return delayMinutes > 0 ? "exclamationmark.triangle" : "bolt.fill"
    }

    private var title: String {
        if delayMinutes == 0 { return "По графику" }
        if delayMinutes > 0 {
            return "Опаздывает " + TripFormat.signedMinutes(delayMinutes)
        }
        return "Впереди " + TripFormat.signedMinutes(delayMinutes)
    }

    var body: some View {
        Chip(text: title, symbol: symbol, tone: tone, onTap: onTap)
    }
}
