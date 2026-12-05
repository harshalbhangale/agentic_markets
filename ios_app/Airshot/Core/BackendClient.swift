import Foundation

/// Calls the Airshot backend with the signed-in user's Privy access token.
final class BackendClient {
    static let shared = BackendClient()

    /// Supplies the current Privy access token. Set by PrivyManager.
    var accessTokenProvider: (() async throws -> String)?

    enum BackendError: LocalizedError {
        case notSignedIn
        case http(Int, String)

        var errorDescription: String? {
            switch self {
            case .notSignedIn: return "You are not signed in."
            case .http(let code, let message): return "Server error \(code): \(message)"
            }
        }
    }

    private let session = URLSession.shared
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: raw) { return date }
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: raw) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date: \(raw)")
        }
        return d
    }()

    /// Resolves an API path, including any query string, against the backend base URL.
    /// appendingPathComponent would percent-encode "?" and drop the query.
    func url(_ path: String) -> URL {
        URL(string: path, relativeTo: Config.backendURL)!.absoluteURL
    }

    /// Builds an authenticated request. Callers add the body and send it.
    func authorizedRequest(_ method: String, _ path: String) async throws -> URLRequest {
        guard let provider = accessTokenProvider else { throw BackendError.notSignedIn }
        var request = URLRequest(url: url(path))
        request.httpMethod = method
        request.setValue("Bearer \(try await provider())", forHTTPHeaderField: "Authorization")
        return request
    }

    func send<T: Decodable>(_ method: String, _ path: String, body: Encodable? = nil, as type: T.Type) async throws -> T {
        var request = try await authorizedRequest(method, path)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(AnyEncodable(body))
        }
        let (data, response) = try await session.data(for: request)
        try Self.check(response, data)
        return try decoder.decode(T.self, from: data)
    }

    /// For endpoints that return no body (e.g. 204 No Content). Checks the status only.
    func sendVoid(_ method: String, _ path: String, body: Encodable? = nil) async throws {
        var request = try await authorizedRequest(method, path)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(AnyEncodable(body))
        }
        let (data, response) = try await session.data(for: request)
        try Self.check(response, data)
    }

    static func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw BackendError.http(http.statusCode, message ?? "request failed")
        }
    }
}

struct EmptyResponse: Decodable {}

/// Wraps any Encodable so it can be passed through a non-generic parameter.
struct AnyEncodable: Encodable {
    private let encodeFn: (Encoder) throws -> Void
    init(_ value: Encodable) { encodeFn = value.encode }
    func encode(to encoder: Encoder) throws { try encodeFn(encoder) }
}
