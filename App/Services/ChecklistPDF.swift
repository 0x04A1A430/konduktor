import Core
import Foundation
import UIKit

// MARK: - ChecklistPDF

/// PDF-выгрузка чек-листа текущего рейса: A4, чёрным по белому.
/// Временный файл отдаётся в `ShareLink`; рендер идёт через `UIGraphicsPDFRenderer`.
enum ChecklistPDF {

    // MARK: Layout

    fileprivate enum Layout {
        static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        static let margin: CGFloat = 40
        static let contentWidth: CGFloat = page.width - margin * 2
        /// После этой отметки строка уходит на следующую страницу.
        static let pageBottom: CGFloat = 780
        static let pageContentBottom: CGFloat = page.height - margin

        static let titleFont = UIFont.systemFont(ofSize: 16, weight: .semibold)
        static let bodyFont = UIFont.systemFont(ofSize: 11)
        static let bodyBoldFont = UIFont.systemFont(ofSize: 11, weight: .semibold)
        static let smallFont = UIFont.systemFont(ofSize: 9)
        static let ink = UIColor.black
    }

    // MARK: Public API

    /// PDF одним куском; бросать тут нечему — рендерер всегда отдаёт данные.
    static func data(trip: Trip, wagon: CheckedWagon) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: Layout.page)
        return renderer.pdfData { context in
            var canvas = Canvas(context: context)
            canvas.beginPage()

            canvas.draw(
                attributed(localized("Journey. · Учёт вагона"), font: Layout.titleFont),
                spacingAfter: 8
            )
            canvas.draw(
                attributed(
                    String(format: localized("Поезд %@"), trip.trainNumber),
                    font: Layout.bodyFont
                ),
                spacingAfter: 2
            )
            canvas.draw(
                attributed(
                    "\(localized("Маршрут")): \(trip.routeTitle)",
                    font: Layout.bodyFont
                ),
                spacingAfter: 2
            )
            canvas.draw(
                attributed(
                    "\(localized("Дата")): \(dateText(trip.startDate, in: trip.stations.first?.timeZone ?? .current))",
                    font: Layout.bodyFont
                ),
                spacingAfter: 14
            )

            for section in CheckSection.allCases {
                canvas.draw(
                    attributed(localized(section.title), font: Layout.bodyBoldFont),
                    spacingAfter: 4
                )
                canvas.rule()
                canvas.space(4)

                let items = ChecklistTemplate.items.filter { $0.section == section }
                for item in items {
                    canvas.draw(
                        itemLine(item, value: wagon.entries.values[item.id]),
                        spacingAfter: 3
                    )

                    if let note = noteText(wagon.entries.notes[item.id]) {
                        canvas.draw(
                            attributed(
                                "\(localized("заметка:")) \(note)",
                                font: Layout.smallFont,
                                indent: 12
                            ),
                            spacingAfter: 3,
                            indent: 12
                        )
                    }
                }

                canvas.space(10)
            }

            drawSignatures(to: &canvas)
        }
    }

    /// Пишет `Journey-check-<поезд>-<yyyyMMdd>.pdf` во временную папку.
    static func fileURL(trip: Trip, wagon: CheckedWagon) throws -> URL {
        let data = data(trip: trip, wagon: wagon)
        let zone = trip.stations.first?.timeZone ?? .current
        let name = "Journey-check-\(safeName(trip.trainNumber))-\(dayStamp(trip.startDate, in: zone)).pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: Content

    private static func itemLine(_ item: CheckItem, value: CheckValue?) -> NSAttributedString {
        let result = NSMutableAttributedString()
        result.append(
            NSAttributedString(
                string: localized(item.title),
                attributes: textAttributes(Layout.bodyFont)
            )
        )
        result.append(
            NSAttributedString(
                string: " — " + valueText(item: item, value: value),
                attributes: textAttributes(Layout.bodyFont)
            )
        )
        if item.isRequired {
            result.append(
                NSAttributedString(
                    string: " " + localized("(обязательно)"),
                    attributes: textAttributes(Layout.smallFont)
                )
            )
        }
        return result
    }

    private static func valueText(item: CheckItem, value: CheckValue?) -> String {
        switch value {
        case .flag(let isOn)?:
            return isOn ? "✓" : "—"
        case .number(let number)?:
            let formatted = numberFormatter.string(from: NSNumber(value: number))
                ?? String(number)
            if let unit = item.unit, !unit.isEmpty {
                return "\(formatted) \(localized(unit))"
            }
            return formatted
        case .text(let text)?:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "—" : trimmed
        case .choice(let choice)?:
            let trimmed = choice.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "—" : localized(trimmed)
        case nil:
            return "—"
        }
    }

    private static func noteText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func drawSignatures(to canvas: inout Canvas) {
        canvas.space(16)
        let blank = String(repeating: "_", count: 28)
        canvas.draw(
            attributed(
                "\(localized("Подписано:")) \(blank)  (\(localized("проводник")))",
                font: Layout.bodyFont
            ),
            spacingAfter: 10
        )
        canvas.draw(
            attributed(
                "\(localized("Подписано:")) \(blank)  (\(localized("ЛНП")))",
                font: Layout.bodyFont
            ),
            spacingAfter: 0
        )
    }

    // MARK: Text

    private static func attributed(
        _ text: String,
        font: UIFont,
        indent: CGFloat = 0
    ) -> NSAttributedString {
        NSAttributedString(string: text, attributes: textAttributes(font, indent: indent))
    }

    private static func textAttributes(
        _ font: UIFont,
        indent: CGFloat = 0
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 1.5
        paragraph.firstLineHeadIndent = indent
        paragraph.headIndent = indent
        paragraph.lineBreakMode = .byWordWrapping
        return [
            .font: font,
            .foregroundColor: Layout.ink,
            .paragraphStyle: paragraph
        ]
    }

    private static func localized(_ key: String) -> String {
        NSLocalizedString(key, comment: "")
    }

    // MARK: Names and dates

    private static let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return formatter
    }()

    private static func dateText(_ date: Date, in timeZone: TimeZone) -> String {
        dateFormatter.timeZone = timeZone
        return dateFormatter.string(from: date)
    }

    private static func dayStamp(_ date: Date, in timeZone: TimeZone) -> String {
        stampFormatter.timeZone = timeZone
        return stampFormatter.string(from: date)
    }

    private static func safeName(_ raw: String) -> String {
        let cleaned = raw.map { character -> Character in
            character.isLetter || character.isNumber ? character : "-"
        }
        let name = String(cleaned)
        return name.isEmpty ? "trip" : name
    }
}

// MARK: - Canvas

/// Курсор по странице A4: переносит строки, когда `y` ушёл за 780.
private struct Canvas {
    let context: UIGraphicsPDFRendererContext
    private var y: CGFloat = 0
    private var didBegin = false

    init(context: UIGraphicsPDFRendererContext) {
        self.context = context
    }

    mutating func beginPage() {
        context.beginPage()
        didBegin = true
        y = ChecklistPDF.Layout.margin
    }

    mutating func draw(
        _ text: NSAttributedString,
        spacingAfter: CGFloat,
        indent: CGFloat = 0
    ) {
        let width = ChecklistPDF.Layout.contentWidth - indent
        let bounds = text.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        let height = ceil(bounds.height) + 1
        ensureSpace(height)
        text.draw(
            with: CGRect(x: ChecklistPDF.Layout.margin + indent, y: y, width: width, height: height),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        y += height + spacingAfter
    }

    mutating func rule() {
        ensureSpace(1)
        let cg = context.cgContext
        cg.saveGState()
        cg.beginPath()
        cg.setStrokeColor(UIColor.black.cgColor)
        cg.setLineWidth(0.5)
        cg.move(to: CGPoint(x: ChecklistPDF.Layout.margin, y: y))
        cg.addLine(to: CGPoint(x: ChecklistPDF.Layout.margin + ChecklistPDF.Layout.contentWidth, y: y))
        cg.strokePath()
        cg.restoreGState()
        y += 1
    }

    mutating func space(_ value: CGFloat) {
        ensureSpace(value)
        y += value
    }

    private mutating func ensureSpace(_ height: CGFloat) {
        if !didBegin {
            beginPage()
            return
        }
        if y > ChecklistPDF.Layout.pageBottom || y + height > ChecklistPDF.Layout.pageContentBottom {
            beginPage()
        }
    }
}
