import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Route path

/// A polyline for a trip plus how it was produced.
public struct RoutePath: Codable, Hashable, Sendable {
    public let points: [Coordinate]
    /// `true` when the path is the straight station-to-station fallback.
    public let isSimplified: Bool

    public init(points: [Coordinate], isSimplified: Bool) {
        self.points = points
        self.isSimplified = isSimplified
    }
}

// MARK: - Polyline codec

/// Google encoded polyline, precision 5 by default.
///
/// The format stores latitude/longitude deltas as signed integers scaled by
/// `10^precision` and then varint-encoded (chunks of 5 bits + 63). Both
/// directions are total: a malformed tail stops decoding, a partial result is
/// returned rather than thrown.
public enum PolylineCodec {

    public static func encode(_ points: [Coordinate], precision: Int = 5) -> String {
        let factor = scale(for: precision)
        var latitude = 0
        var longitude = 0
        var output = ""
        output.reserveCapacity(points.count * 12)

        for point in points {
            let nextLatitude = Int((point.latitude * factor).rounded())
            let nextLongitude = Int((point.longitude * factor).rounded())
            output += encodeValue(nextLatitude - latitude)
            output += encodeValue(nextLongitude - longitude)
            latitude = nextLatitude
            longitude = nextLongitude
        }
        return output
    }

    public static func decode(_ string: String, precision: Int = 5) -> [Coordinate] {
        let factor = scale(for: precision)
        let bytes = Array(string.utf8)
        var index = 0
        var latitude = 0
        var longitude = 0
        var points: [Coordinate] = []

        while index < bytes.count {
            guard
                let deltaLatitude = decodeValue(bytes, &index),
                let deltaLongitude = decodeValue(bytes, &index)
            else { break }

            latitude += deltaLatitude
            longitude += deltaLongitude
            points.append(
                Coordinate(
                    latitude: Double(latitude) / factor,
                    longitude: Double(longitude) / factor
                )
            )
        }
        return points
    }

    private static func scale(for precision: Int) -> Double {
        var factor = 1.0
        if precision > 0 {
            for _ in 0..<precision { factor *= 10 }
        }
        return factor
    }

    private static func encodeValue(_ value: Int) -> String {
        var encoded = value < 0 ? ~(value << 1) : (value << 1)
        var bytes: [UInt8] = []
        while encoded >= 0x20 {
            bytes.append(UInt8((0x20 | (encoded & 0x1f)) + 63))
            encoded >>= 5
        }
        bytes.append(UInt8(encoded + 63))
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func decodeValue(_ bytes: [UInt8], _ index: inout Int) -> Int? {
        var result = 0
        var shift = 0

        while true {
            guard index < bytes.count else { return nil }
            let byte = Int(bytes[index]) - 63
            index += 1
            guard byte >= 0 else { return nil }

            result |= (byte & 0x1f) << shift
            shift += 5
            if byte < 0x20 { break }
            if shift > 60 { return nil }
        }

        return (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
    }
}

// MARK: - Errors

public enum RouteGeometryError: Error, Equatable {
    case notEnoughPoints
    case badResponse
    case noCache
}

// MARK: - Provider

public protocol RouteGeometryProvider: Sendable {
    func geometry(for trip: Trip) async throws -> RoutePath
}

// MARK: - Straight provider

/// Two or more station coordinates joined by straight chords.
///
/// The coordinates come from `Station.coordinate` when set and otherwise from
/// `Resources/station_coords.json`; stations that resolve to nothing are
/// skipped. The result is marked `isSimplified` because it is a fallback.
public struct StraightGeometryProvider: RouteGeometryProvider, Sendable {

    public init() {}

    public func geometry(for trip: Trip) async throws -> RoutePath {
        let points = trip.stations.compactMap { CoordinateResolver.coordinate(for: $0) }
        guard points.count >= 2 else { throw RouteGeometryError.notEnoughPoints }
        return RoutePath(points: points, isSimplified: true)
    }
}

// MARK: - Bundled provider

/// Geometry from `Resources/bundled_geometry.json`.
///
/// The file maps a `"train:from-to"` key to an encoded polyline. An unknown
/// train falls back to ``StraightGeometryProvider``.
public struct BundledGeometryProvider: RouteGeometryProvider, Sendable {

    public init() {}

    public func geometry(for trip: Trip) async throws -> RoutePath {
        for key in RouteGeometryKeys.keys(for: trip) {
            guard let encoded = Self.encoded[key] else { continue }
            let points = PolylineCodec.decode(encoded)
            if points.count >= 2 {
                return RoutePath(points: points, isSimplified: false)
            }
        }
        return try await StraightGeometryProvider().geometry(for: trip)
    }

    private static let encoded: [String: String] = load()

    private static func load() -> [String: String] {
        guard
            let url = Bundle.module.url(forResource: "bundled_geometry", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            return [:]
        }
        return decoded
    }
}

// MARK: - Remote provider

/// Geometry from `GET {base}/geometry?train=&from=&to=`.
///
/// The response is `{"polyline": "...", "precision": 5}`. Every successful
/// answer is written to a disk cache (one file per key, file name is the
/// SHA-256 of the key, content is the encoded polyline). When the network
/// fails the cached value is returned if present, otherwise the call throws.
public struct RemoteGeometryProvider: RouteGeometryProvider, Sendable {

    public let baseURL: URL
    public let cacheDirectory: URL?

    private let timeout: TimeInterval

    public init(baseURL: URL, cacheDirectory: URL? = nil) {
        self.baseURL = baseURL
        self.cacheDirectory = cacheDirectory
        self.timeout = 20
    }

    public func geometry(for trip: Trip) async throws -> RoutePath {
        let cacheKey = RouteGeometryKeys.keys(for: trip).first
            ?? trip.trainNumber.trimmingCharacters(in: .whitespacesAndNewlines)

        if let cached = cachedPath(for: cacheKey) { return cached }

        guard let request = makeRequest(for: trip) else {
            throw RouteGeometryError.badResponse
        }

        do {
            let (data, response) = try await Self.fetch(request, timeout: timeout)
            guard
                let http = response as? HTTPURLResponse,
                (200..<300).contains(http.statusCode)
            else {
                throw RouteGeometryError.badResponse
            }

            let payload = try JSONDecoder().decode(Payload.self, from: data)
            guard !payload.polyline.isEmpty else { throw RouteGeometryError.badResponse }

            let points = PolylineCodec.decode(payload.polyline, precision: payload.precision ?? 5)
            guard points.count >= 2 else { throw RouteGeometryError.badResponse }

            store(payload.polyline, for: cacheKey)
            return RoutePath(points: points, isSimplified: false)
        } catch {
            if let cached = cachedPath(for: cacheKey) { return cached }
            if let geometryError = error as? RouteGeometryError { throw geometryError }
            throw RouteGeometryError.noCache
        }
    }

    // MARK: Request

    private func makeRequest(for trip: Trip) -> URLRequest? {
        let endpoint = baseURL.appendingPathComponent("geometry")
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "train", value: trip.trainNumber),
            URLQueryItem(name: "from", value: trip.stations.first?.name ?? ""),
            URLQueryItem(name: "to", value: trip.stations.last?.name ?? ""),
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        return request
    }

    private static func fetch(
        _ request: URLRequest,
        timeout: TimeInterval
    ) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData

        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        return try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let data, let response else {
                    continuation.resume(throwing: RouteGeometryError.badResponse)
                    return
                }
                continuation.resume(returning: (data, response))
            }
            task.resume()
        }
    }

    private struct Payload: Decodable {
        let polyline: String
        let precision: Int?
    }

    // MARK: Cache

    private var resolvedCacheDirectory: URL? {
        if let cacheDirectory { return cacheDirectory }
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("RouteGeometry", isDirectory: true)
    }

    private func cacheURL(for key: String) -> URL? {
        resolvedCacheDirectory?.appendingPathComponent(SHA256.hex(key))
    }

    private func cachedPath(for key: String) -> RoutePath? {
        guard
            let url = cacheURL(for: key),
            let data = try? Data(contentsOf: url),
            let text = String(data: data, encoding: .utf8)
        else { return nil }

        let encoded = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !encoded.isEmpty else { return nil }

        let points = PolylineCodec.decode(encoded)
        guard points.count >= 2 else { return nil }
        return RoutePath(points: points, isSimplified: false)
    }

    private func store(_ encoded: String, for key: String) {
        guard let url = cacheURL(for: key) else { return }
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try? Data(encoded.utf8).write(to: url, options: [.atomic])
    }
}

// MARK: - Keys

/// `"train:from-to"` keys shared by the bundled and remote providers.
enum RouteGeometryKeys {

    /// Candidates in lookup order: the normalised train number first, then the
    /// number exactly as stored on the trip.
    static func keys(for trip: Trip) -> [String] {
        let first = (trip.stations.first?.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let last = (trip.stations.last?.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, !last.isEmpty else { return [] }

        let raw = trip.trainNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = ScheduleCatalog.normalizeTrainNumber(raw)

        var numbers: [String] = []
        for candidate in [normalized, raw] where !candidate.isEmpty {
            if !numbers.contains(candidate) { numbers.append(candidate) }
        }
        return numbers.map { "\($0):\(first)-\(last)" }
    }
}

// MARK: - SHA-256

/// Minimal SHA-256, used only to name cache files deterministically.
private enum SHA256 {

    private static let constants: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hex(_ text: String) -> String {
        let message = Array(text.utf8)
        var hashes: [UInt32] = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
        ]

        var padded = message
        padded.append(0x80)
        while padded.count % 64 != 56 { padded.append(0) }
        let bitLength = UInt64(message.count) * 8
        for shift in stride(from: 56, through: 0, by: -8) {
            padded.append(UInt8(truncatingIfNeeded: bitLength >> shift))
        }

        var words = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: padded.count, by: 64) {
            for index in 0..<16 {
                let offset = chunk + index * 4
                words[index] = (UInt32(padded[offset]) << 24)
                    | (UInt32(padded[offset + 1]) << 16)
                    | (UInt32(padded[offset + 2]) << 8)
                    | UInt32(padded[offset + 3])
            }
            for index in 16..<64 {
                let s0 = rotateRight(words[index - 15], 7)
                    ^ rotateRight(words[index - 15], 18)
                    ^ (words[index - 15] >> 3)
                let s1 = rotateRight(words[index - 2], 17)
                    ^ rotateRight(words[index - 2], 19)
                    ^ (words[index - 2] >> 10)
                words[index] = words[index - 16] &+ s0 &+ words[index - 7] &+ s1
            }

            var a = hashes[0]
            var b = hashes[1]
            var c = hashes[2]
            var d = hashes[3]
            var e = hashes[4]
            var f = hashes[5]
            var g = hashes[6]
            var h = hashes[7]

            for index in 0..<64 {
                let s1 = rotateRight(e, 6) ^ rotateRight(e, 11) ^ rotateRight(e, 25)
                let choose = (e & f) ^ (~e & g)
                let temp1 = h &+ s1 &+ choose &+ constants[index] &+ words[index]
                let s0 = rotateRight(a, 2) ^ rotateRight(a, 13) ^ rotateRight(a, 22)
                let majority = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ majority

                h = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b
                b = a
                a = temp1 &+ temp2
            }

            hashes[0] = hashes[0] &+ a
            hashes[1] = hashes[1] &+ b
            hashes[2] = hashes[2] &+ c
            hashes[3] = hashes[3] &+ d
            hashes[4] = hashes[4] &+ e
            hashes[5] = hashes[5] &+ f
            hashes[6] = hashes[6] &+ g
            hashes[7] = hashes[7] &+ h
        }

        return hashes.map { String(format: "%08x", $0) }.joined()
    }

    private static func rotateRight(_ value: UInt32, _ amount: Int) -> UInt32 {
        (value >> UInt32(amount)) | (value << UInt32(32 - amount))
    }
}
