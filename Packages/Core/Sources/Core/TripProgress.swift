import Foundation

/// Доля полосы прогресса — та же логика, что у Live Activity:
/// в пути растёт по текущему перегону, на стоянке идёт назад к нулю,
/// на финише полная. Без этого полоса показывала «прогресс рейса»,
/// и было непонятно, что именно она отражает.
public enum TripProgress {

    public static func barValue(_ runtime: TripRuntime) -> Double {
        if case .finished = runtime.phase { return 1 }

        let stations = runtime.stations

        switch runtime.phase {
        case .dwelling(let index):
            guard stations.indices.contains(index) else { break }
            let station = stations[index]
            if let arrival = station.arrival,
               let departure = station.departure,
               departure > arrival {
                let elapsed = runtime.now.timeIntervalSince(arrival)
                let total = departure.timeIntervalSince(arrival)
                return 1 - min(max(elapsed / total, 0), 1)
            }

        case .inTransit(let from):
            let next = from + 1
            if stations.indices.contains(from),
               stations.indices.contains(next),
               let departure = stations[from].departure,
               let arrival = stations[next].arrival,
               arrival > departure {
                let elapsed = runtime.now.timeIntervalSince(departure)
                let total = arrival.timeIntervalSince(departure)
                return min(max(elapsed / total, 0), 1)
            }

        default:
            break
        }

        return min(max(runtime.progress, 0), 1)
    }

    /// Полоса на стоянке и на финише серая: она не «едет вперёд».
    public static func isPaused(_ runtime: TripRuntime) -> Bool {
        switch runtime.phase {
        case .dwelling, .finished: return true
        default: return false
        }
    }
}
