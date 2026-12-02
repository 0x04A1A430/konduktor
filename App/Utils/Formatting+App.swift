import Foundation
import Core

// MARK: - Date formatting

extension Date {
    func appClock(_ timeZone: TimeZone = .current) -> String {
        TripFormat.clock(self, in: timeZone)
    }

    func appShortDate(_ timeZone: TimeZone = .current) -> String {
        TripFormat.shortDate(self, in: timeZone)
    }
}

// MARK: - Version

enum AppVersion {
    static var display: String {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        guard let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              !build.isEmpty else {
            return version
        }
        return "\(version) (\(build))"
    }
}
