import Foundation

// MARK: - Input

/// One ground-speed observation. `speed` is metres per second, positive along the route.
public struct SpeedSample: Sendable {
    public let speed: Double
    public let timestamp: Date

    public init(speed: Double, timestamp: Date) {
        self.speed = speed
        self.timestamp = timestamp
    }
}

// MARK: - Estimator

/// Pure-logic delay estimator.
///
/// It does not touch CoreLocation: the caller feeds speed samples, the remaining
/// planned distance and "now"; the estimator answers "how many minutes late/early
/// will we be if we keep the current pace?".
///
/// Model:
/// 1. Samples are sorted by timestamp and clamped to `speedRange` (3...40 m/s) so
///    GPS drop-outs and single-tick spikes cannot dominate.
/// 2. A plain exponential moving average (`smoothingFactor`) removes jitter — no
///    Kalman filter, deliberately, so the behaviour stays auditable.
/// 3. Remaining time at the smoothed speed is compared with the remaining time at
///    `nominalSpeed` (the compiled timetable implies ~72 km/h, 20 m/s).
/// 4. Differences below `deadbandMinutes` are reported as "on time" (0), because
///    GPS noise must not make the banner flicker.
/// 5. The result is clamped to `resultRange` (-30...120 minutes).
///
/// Returns `nil` when there is not enough signal to say anything: fewer than two
/// samples, a span shorter than `minimumSpan` (60 s), or samples older than
/// `maximumSampleAge` compared with `now`.
public enum DelayEstimator {

    /// Below this speed a train is treated as standing still.
    public static let minimumSpeed: Double = 3
    /// Above this speed the reading is treated as noise.
    public static let maximumSpeed: Double = 40
    /// Speed the timetable assumes (m/s): 20 m/s ≈ 72 km/h.
    public static let nominalSpeed: Double = 20
    /// EMA weight of the newest sample (0...1).
    public static let smoothingFactor: Double = 0.35
    /// Minimum observation span, seconds.
    public static let minimumSpan: TimeInterval = 60
    /// Samples older than this are considered stale, seconds.
    public static let maximumSampleAge: TimeInterval = 30 * 60
    /// Delays smaller than this are reported as zero, minutes.
    public static let deadbandMinutes: Int = 2
    /// Output clamp, minutes.
    public static let resultRange: ClosedRange<Int> = -30...120

    public static func estimate(samples: [SpeedSample], plannedDistanceRemaining: Double, now: Date) -> Int? {
        guard samples.count >= 2 else { return nil }

        let ordered = samples.sorted { $0.timestamp < $1.timestamp }
        guard let first = ordered.first, let last = ordered.last else { return nil }
        guard last.timestamp.timeIntervalSince(first.timestamp) >= minimumSpan else { return nil }
        guard now.timeIntervalSince(last.timestamp) <= maximumSampleAge else { return nil }

        var smoothed: Double?
        for sample in ordered {
            let clamped = min(max(sample.speed, minimumSpeed), maximumSpeed)
            guard let previous = smoothed else {
                smoothed = clamped
                continue
            }
            smoothed = smoothingFactor * clamped + (1 - smoothingFactor) * previous
        }

        guard let speed = smoothed, speed > 0 else { return nil }

        // Already there: nothing left to be late for.
        guard plannedDistanceRemaining > 0 else { return 0 }

        let projectedSeconds = plannedDistanceRemaining / speed
        let plannedSeconds = plannedDistanceRemaining / nominalSpeed
        let delaySeconds = projectedSeconds - plannedSeconds

        // `.rounded()` on a Double then `Int(_:)` avoids `Int(Double)` truncation drift.
        let minutes = Int((delaySeconds / 60).rounded())
        let deadbanded = abs(minutes) < deadbandMinutes ? 0 : minutes
        return min(max(deadbanded, resultRange.lowerBound), resultRange.upperBound)
    }
}
