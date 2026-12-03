//
//  AppGroup.swift
//  Konduktor — shared between App and Widget extension.
//
//  Single resolution point for the App Group identifier. The value comes from
//  the built Info.plist (`AppGroupIdentifier`), which Xcode expands from the
//  `AppGroupIdentifier` build setting (`group.$(AppIdentifierPrefix)ru.konduktor.app`)
//  and therefore carries the team prefix of the signing identity.
//
//  Re-signed builds (AltStore/SideStore and friends) may replace the
//  entitlement with a different team prefix while the Info.plist keeps the
//  value baked at build time. Resolution therefore probes the candidates and
//  takes the first one that actually yields a container; on a total miss it
//  still returns a string, `containerURL` is `nil` and `defaults` degrades to
//  `.standard` — never crashes.
//

import Foundation

public enum AppGroup {

    /// Last-resort literal, also written to Info.plist as
    /// `AppGroupIdentifierFallback` so the value survives builds with an empty
    /// `AppIdentifierPrefix` (simulator, unsigned CI, sideload).
    private static let literalFallback = "group.ru.konduktor.app"

    private static let resolution: (identifier: String, container: URL?) = resolve()

    /// Resolved App Group id (Info.plist → fallback key → literal).
    public static var identifier: String { resolution.identifier }

    /// Shared container, or `nil` when the build has no matching entitlement.
    public static var containerURL: URL? { resolution.container }

    /// Shared `UserDefaults` (suite of `identifier`) or `.standard` when the
    /// group is unavailable to this process.
    private static let sharedDefaults: UserDefaults = {
        guard resolution.container != nil,
              let suite = UserDefaults(suiteName: resolution.identifier) else {
            return .standard
        }
        return suite
    }()

    public static var defaults: UserDefaults { sharedDefaults }

    // MARK: - Resolution

    private static func resolve() -> (identifier: String, container: URL?) {
        var candidates: [String] = []

        for key in ["AppGroupIdentifier", "AppGroupIdentifierFallback"] {
            guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { continue }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // Empty or an unexpanded build setting (`$(...)`) is not usable.
            guard !value.isEmpty, !value.contains("$(") else { continue }
            if !candidates.contains(value) { candidates.append(value) }
        }
        if !candidates.contains(literalFallback) { candidates.append(literalFallback) }

        for candidate in candidates {
            if let url = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: candidate
            ) {
                logOnce(
                    "resolved \"\(candidate)\"" +
                    (candidate == candidates[0] ? "" : " (fallback)")
                )
                return (candidate, url)
            }
        }

        // No candidate maps to a container: keep the most specific name but
        // hand out `.standard` so the app still runs (widget data will be empty).
        logOnce("no container for \(candidates); using UserDefaults.standard")
        return (candidates[0], nil)
    }

    /// `print` once per process, DEBUG builds only.
    private static func logOnce(_ message: @autoclosure () -> String) {
        #if DEBUG
        print("[AppGroup] \(message())")
        #endif
    }
}
