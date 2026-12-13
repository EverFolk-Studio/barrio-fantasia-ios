import Foundation

public enum APIError: LocalizedError, Sendable {
    case invalidURL
    case networkError(String)
    case invalidResponse(Int)
    case unauthorized
    case decodingError

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Dirección de servidor no válida."
        case .networkError(let msg): return "Error de red: \(msg)"
        case .invalidResponse(let code): return "Respuesta del servidor no esperada (código \(code))."
        case .unauthorized: return "Sesión caducada o credenciales incorrectas."
        case .decodingError: return "No se pudo interpretar la respuesta del servidor."
        }
    }
}

public struct UserProfile: Codable, Sendable {
    public let id: String
    public let email: String
    public let verified: Bool
}

public final class APIService: Sendable {
    public static let shared = APIService()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    public func logout() {
        if let storage = session.configuration.httpCookieStorage,
           let cookies = storage.cookies {
            for cookie in cookies {
                storage.deleteCookie(cookie)
            }
        }
    }

    public var serverURL: URL? {
        guard let saved = UserDefaults.standard.string(forKey: "barrio_server_url"),
              !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = URL(string: saved),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" else {
            return nil
        }
        return url
    }

    @discardableResult
    public func setServerURL(_ urlString: String) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: "barrio_server_url")
            return true
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              url.host != nil else {
            return false
        }
        UserDefaults.standard.set(trimmed, forKey: "barrio_server_url")
        return true
    }

    public func checkHealth() async -> Bool {
        guard let base = serverURL,
              let url = URL(string: "/api/health", relativeTo: base) else { return false }
        do {
            let (_, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse else { return false }
            return http.statusCode == 200
        } catch {
            return false
        }
    }

    public func login(email: String, pass: String) async throws -> UserProfile {
        guard let base = serverURL,
              let url = URL(string: "/api/login", relativeTo: base) else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = ["email": email, "password": pass]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse(0) }

        if http.statusCode == 401 {
            throw APIError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            throw APIError.invalidResponse(http.statusCode)
        }

        struct LoginResponse: Codable {
            let user: UserProfile
        }

        let decoded = try JSONDecoder().decode(LoginResponse.self, from: data)
        return decoded.user
    }

    public func fetchCurrentMe() async throws -> UserProfile {
        guard let base = serverURL,
              let url = URL(string: "/api/me", relativeTo: base) else { throw APIError.invalidURL }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse(0) }
        guard http.statusCode == 200 else { throw APIError.unauthorized }

        struct MeResponse: Codable {
            let user: UserProfile
        }
        return try JSONDecoder().decode(MeResponse.self, from: data).user
    }

    public func toggleMatchSignup(matchId: String) async throws -> Bool {
        guard let base = serverURL,
              let encodedId = matchId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "/api/matches/\(encodedId)/toggle-sign", relativeTo: base) else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { return false }
        if http.statusCode == 401 {
            logout()
            throw APIError.unauthorized
        }
        return (200...299).contains(http.statusCode)
    }

    public func submitVote<T: Encodable & Sendable>(voteId: String, payload: T) async throws -> Bool {
        guard let base = serverURL,
              let encodedId = voteId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "/api/docs/votes/\(encodedId)", relativeTo: base) else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(payload)
        let (_, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { return false }
        if http.statusCode == 401 {
            logout()
            throw APIError.unauthorized
        }
        return (200...299).contains(http.statusCode)
    }
}
