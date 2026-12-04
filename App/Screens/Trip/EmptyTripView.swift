import Core
import SwiftUI

/// Пустое состояние экрана рейса: документ-блок.
///
/// Сверху капс-лейбл и заголовок, ниже — панель последнего рейса с повтором,
/// затем недавние маршруты и кнопки старта. Демо-рейс живёт в
/// Настройках → Поведение.
struct EmptyTripView: View {
    let onStart: () -> Void

    @EnvironmentObject private var store: TripStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxxl) {
                headerBlock

                if let last = store.history.first {
                    lastTripBlock(last)
                }

                recentBlock

                actionsBlock
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.xxl)
            .padding(.bottom, Theme.Space.xxxl)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : Metrics.rise)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            guard !reduceMotion else {
                appeared = true
                return
            }
            withAnimation(.easeOut(duration: Metrics.appearDuration)) {
                appeared = true
            }
        }
    }

    // MARK: - Header

    private var headerBlock: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                SectionLabel("Нет рейса")

                Text("Начать рейс")
                    .font(Theme.Typo.title1)
                    .foregroundColor(Theme.Color.textPrimary)
            }

            Text("Добавь рейс, и я посчитаю время до каждой станции")
                .font(Theme.Typo.body)
                .foregroundColor(Theme.Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Last trip

    /// Панель последнего рейса: шапка с поездом и маршрутом, ниже две строки
    /// действий через волосяную линию.
    private func lastTripBlock(_ record: TripRecord) -> some View {
        Panel(padding: 0) {
            VStack(spacing: 0) {
                lastTripHeader(record)
                hairline
                repeatRow(record.trip)
                hairline
                otherDateRow
            }
        }
    }

    private func lastTripHeader(_ record: TripRecord) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Последний рейс")

            HStack(spacing: Theme.Space.s) {
                Text(verbatim: record.trip.trainNumber)
                    .font(Theme.Typo.data)
                    .foregroundColor(Theme.Color.accentText)

                Text(verbatim: routeLine(record.trip))
                    .font(Theme.Typo.body)
                    .foregroundColor(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            dateLine(record.trip)
                .font(Theme.Typo.footnote)
                .foregroundColor(Theme.Color.textTertiary)
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// «3 дек · стоянка 30 мин»: дата первого отправления и выдержка на
    /// конечной перед возможным обратным рейсом.
    private func dateLine(_ trip: Trip) -> Text {
        let zone = trip.stations.first?.timeZone ?? .current
        let departure = trip.firstDeparture ?? trip.startDate
        return Text(verbatim: "\(TripFormat.shortDate(departure, in: zone)) · ")
            + Text("стоянка \(dwell) мин")
    }

    private func repeatRow(_ trip: Trip) -> some View {
        Button {
            startRepeat(trip)
        } label: {
            rowLabel("Повторить рейс", accent: true, chevron: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text("Повторить рейс") + Text(verbatim: " \(trip.trainNumber) \(routeLine(trip))")
        )
    }

    private var otherDateRow: some View {
        Button {
            Haptics.selection()
            onStart()
        } label: {
            rowLabel("Другая дата", accent: false, chevron: false)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Recent routes

    @ViewBuilder
    private var recentBlock: some View {
        let trips = recentTrips
        if !trips.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                SectionLabel("Недавние маршруты")

                Panel(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(trips.indices), id: \.self) { index in
                            recentRow(trips[index])
                            if index < trips.count - 1 {
                                hairline
                            }
                        }
                    }
                }
            }
        }
    }

    private func recentRow(_ trip: Trip) -> some View {
        Button {
            startRepeat(trip)
        } label: {
            HStack(spacing: Theme.Space.s) {
                Text(verbatim: trip.trainNumber)
                    .font(Theme.Typo.data)
                    .foregroundColor(Theme.Color.textSecondary)

                Text(verbatim: routeLine(trip))
                    .font(Theme.Typo.body)
                    .foregroundColor(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(Theme.Typo.caption)
                    .foregroundColor(Theme.Color.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Space.card)
            .frame(minHeight: Theme.Metric.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text("Повторить рейс") + Text(verbatim: " \(trip.trainNumber) \(routeLine(trip))")
        )
    }

    /// До трёх последних разных маршрутов, кроме показанного в панели.
    private var recentTrips: [Trip] {
        guard let last = store.history.first else { return [] }

        var seen: Set<String> = [routeKey(last.trip)]
        var trips: [Trip] = []
        for record in store.history.dropFirst() {
            let key = routeKey(record.trip)
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            trips.append(record.trip)
            if trips.count == Metrics.recentLimit { break }
        }
        return trips
    }

    private func routeKey(_ trip: Trip) -> String {
        let first = trip.stations.first?.name ?? ""
        let last = trip.stations.last?.name ?? ""
        return "\(first)|\(last)"
    }

    // MARK: - Actions

    private var actionsBlock: some View {
        VStack(spacing: Theme.Space.s) {
            Button {
                Haptics.impact()
                onStart()
            } label: {
                Text("Начать рейс")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButton())
            .frame(maxWidth: .infinity)

            // Обратный рейс — сразу после завершения предыдущего.
            if store.canStartReverseTrip {
                Button {
                    Haptics.impact()
                    store.startReverseTrip()
                } label: {
                    Text("Обратный рейс")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(QuietButton())
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Repeat

    /// Тот же рейс, но с сегодняшней датой: из графика через `TripBuilder`,
    /// а если поезда в каталоге нет — сдвигом записанного рейса на целые сутки.
    private func startRepeat(_ trip: Trip) {
        Haptics.impact()
        store.startTrip(repeated(trip, on: store.now))
    }

    private func repeated(_ trip: Trip, on day: Date) -> Trip {
        guard let first = trip.stations.first, let last = trip.stations.last else { return trip }

        if let template = ScheduleCatalog.template(for: trip.trainNumber),
           let fresh = TripBuilder.makeTrip(
            template: template,
            from: first.name,
            to: last.name,
            departureDay: day
           ) {
            return fresh
        }

        return shifted(trip, to: day)
    }

    /// Сдвиг сохранённого рейса на целые сутки: у каждой станции остаются
    /// прежние часы и минуты, меняется только дата.
    private func shifted(_ trip: Trip, to day: Date) -> Trip {
        guard let first = trip.stations.first else { return trip }

        var originCalendar = Calendar(identifier: .gregorian)
        originCalendar.timeZone = first.timeZone
        let origin = trip.firstDeparture ?? trip.startDate
        let days = originCalendar.dateComponents(
            [.day],
            from: originCalendar.startOfDay(for: origin),
            to: originCalendar.startOfDay(for: day)
        ).day ?? 0

        var moved = trip
        moved.id = UUID()
        moved.stations = trip.stations.map { station in
            var copy = station
            copy.id = UUID()

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = station.timeZone
            copy.arrival = station.arrival.flatMap {
                calendar.date(byAdding: .day, value: days, to: $0)
            }
            copy.departure = station.departure.flatMap {
                calendar.date(byAdding: .day, value: days, to: $0)
            }
            return copy
        }
        moved.startDate = moved.stations.first?.departure
            ?? moved.stations.first?.arrival
            ?? trip.startDate
        return moved
    }

    // MARK: - Pieces

    /// Строка действия панели: текст и, если нужно, шеврон справа.
    private func rowLabel(
        _ title: LocalizedStringKey,
        accent: Bool,
        chevron: Bool
    ) -> some View {
        HStack(spacing: Theme.Space.s) {
            Text(title)
                .font(Theme.Typo.button)
                .foregroundColor(accent ? Theme.Color.primary : Theme.Color.textSecondary)

            Spacer(minLength: 0)

            if chevron {
                Image(systemName: "chevron.right")
                    .font(Theme.Typo.caption)
                    .foregroundColor(Theme.Color.textTertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Theme.Space.card)
        .frame(minHeight: Theme.Metric.buttonHeight)
        .contentShape(Rectangle())
    }

    private var hairline: some View {
        Rule(color: Theme.Color.outlineVariant, height: Theme.Metric.hairline)
    }

    /// «Саратов-1 → Москва-Павелецкая» одной строкой.
    private func routeLine(_ trip: Trip) -> String {
        let first = trip.stations.first?.name ?? ""
        let last = trip.stations.last?.name ?? ""
        if first.isEmpty || last.isEmpty || first == last { return first + last }
        return "\(first) → \(last)"
    }

    /// Выдержка на конечной, та же, что считает обратный рейс.
    private var dwell: Int {
        Int(TripReversal.defaultTurnaround / 60)
    }
}

// MARK: - Metrics

private enum Metrics {
    static let rise: CGFloat = 4
    static let appearDuration: Double = 0.2
    static let recentLimit = 3
}
