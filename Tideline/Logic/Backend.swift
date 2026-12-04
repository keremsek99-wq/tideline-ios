import Foundation
import Security

/// Talks to the Supabase backend: anonymous session, scan, tide, data deletion.
actor Backend {
    static let shared = Backend()

    enum BackendError: LocalizedError {
        case notConfigured
        case rateLimited
        case tooShort
        case server(Int)
        case decoding

        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Scanning isn't available yet. Try again later."
            case .rateLimited: return "You've scanned a lot today. Try again tomorrow."
            case .tooShort: return "Tell us a little more about your week."
            case .server: return "The scan didn't go through. Check your connection and try again."
            case .decoding: return "The scan came back in a shape we didn't expect. Try again."
            }
        }
    }

    struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var userID: String
    }

    struct ScanResponse: Decodable {
        var role: String
        var socCode: String?
        var tide: TideConfig
        var tasks: [WorkTask]
    }

    /// An O*NET occupation, from search or the popular list.
    struct Occupation: Decodable, Identifiable, Hashable {
        var socCode: String
        var title: String
        var id: String { socCode }

        enum CodingKeys: String, CodingKey {
            case socCode = "soc_code"
            case title
        }

        init(socCode: String, title: String) {
            self.socCode = socCode
            self.title = title
        }
    }

    /// The typical week of an occupation, scored against the current tide.
    struct AtlasResponse: Decodable {
        var socCode: String
        var title: String
        var tasks: [WorkTask]
    }

    /// One charted occupation in the atlas rankings, against the current tide.
    struct AtlasJob: Decodable, Identifiable, Hashable {
        var socCode: String
        var title: String
        var underwaterShare: Double
        var horizonMonths: Double?
        var id: String { socCode }
        var occupation: Occupation { Occupation(socCode: socCode, title: title) }
    }

    private struct AtlasRankings: Decodable {
        var jobs: [AtlasJob]
    }

    private var session: Session?
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    // MARK: Public

    func scan(role: String, week: String) async throws -> ScanResponse {
        let body = try JSONSerialization.data(withJSONObject: ["role": role, "week": week])
        let data = try await call(path: "/functions/v1/scan", method: "POST", body: body, authorized: true)
        do {
            return try decoder.decode(ScanResponse.self, from: data)
        } catch {
            throw BackendError.decoding
        }
    }

    /// Occupations whose title is closest to `query` (trigram match on O*NET titles).
    /// Every occupation in the same SOC minor group as `soc` (e.g. 11-2xxx for 11-2021.00): the jobs next door.
    func neighbours(of soc: String) async throws -> [Occupation] {
        let prefix = String(soc.prefix(4))
        guard prefix.count == 4, prefix.allSatisfy({ $0.isNumber || $0 == "-" }) else { return [] }
        let path = "/rest/v1/occupations?select=soc_code,title&soc_code=like.\(prefix)*&order=soc_code&limit=60"
        let data = try await call(path: path, method: "GET", body: nil, authorized: false)
        return try JSONDecoder().decode([Occupation].self, from: data)
    }

    func searchOccupations(_ query: String) async throws -> [Occupation] {
        let body = try JSONSerialization.data(withJSONObject: ["q": query, "k": 10] as [String: Any])
        let data = try await call(path: "/rest/v1/rpc/match_occupations", method: "POST", body: body, authorized: false)
        do {
            return try JSONDecoder().decode([Occupation].self, from: data)
        } catch {
            throw BackendError.decoding
        }
    }

    /// An occupation's typical week as an island. Built once per occupation on the server, then cached.
    func atlas(soc: String) async throws -> AtlasResponse {
        let body = try JSONSerialization.data(withJSONObject: ["soc": soc])
        let data = try await call(path: "/functions/v1/atlas", method: "POST", body: body, authorized: true)
        do {
            return try decoder.decode(AtlasResponse.self, from: data)
        } catch {
            throw BackendError.decoding
        }
    }

    /// Every occupation charted so far, with its share underwater and horizon.
    func atlasRankings() async throws -> [AtlasJob] {
        let body = try JSONSerialization.data(withJSONObject: ["list": true])
        let data = try await call(path: "/functions/v1/atlas", method: "POST", body: body, authorized: true)
        do {
            return try decoder.decode(AtlasRankings.self, from: data).jobs
        } catch {
            throw BackendError.decoding
        }
    }

    /// Newest tide measurement, or nil when offline / not configured.
    func latestTide() async -> TideConfig? {
        struct Row: Decodable {
            var h50_hours: Double
            var measured_at: String
            var reliability: Double
            var source: String
        }
        guard AppConfig.backendConfigured else { return nil }
        let data = try? await call(
            path: "/rest/v1/tide_configs?select=h50_hours,measured_at,reliability,source&order=measured_at.desc,id.desc&limit=1",
            method: "GET", body: nil, authorized: false
        )
        guard let data, let row = try? JSONDecoder().decode([Row].self, from: data).first else { return nil }
        var tide = TideConfig.fallback
        tide.h50Hours = row.h50_hours
        tide.measuredAt = row.measured_at
        tide.reliability = row.reliability
        tide.source = row.source
        return tide
    }

    /// Deletes the server copy of the user's island (profile cascade) and forgets the session.
    func deleteRemoteData() async {
        let hasSession = session != nil || Keychain.read("session") != nil
        if AppConfig.backendConfigured && hasSession {
            let current = try? await validSession()
            if let current {
                _ = try? await call(path: "/rest/v1/profiles?id=eq.\(current.userID)", method: "DELETE", body: nil, authorized: true)
            }
        }
        session = nil
        Keychain.delete("session")
    }

    // MARK: Session

    private func validSession() async throws -> Session {
        if session == nil, let data = Keychain.read("session") {
            session = try? JSONDecoder().decode(Session.self, from: data)
        }
        if let s = session, s.expiresAt > Date().addingTimeInterval(60) { return s }
        if let s = session {
            let refreshed = try? await refresh(s.refreshToken)
            if let refreshed { return store(refreshed) }
        }
        let fresh = try await signInAnonymously()
        return store(fresh)
    }

    private func store(_ s: Session) -> Session {
        session = s
        if let data = try? JSONEncoder().encode(s) { Keychain.write("session", data) }
        return s
    }

    private struct TokenResponse: Decodable {
        var access_token: String
        var refresh_token: String
        var expires_in: Double
        struct User: Decodable { var id: String }
        var user: User
    }

    private func signInAnonymously() async throws -> Session {
        let body = try JSONSerialization.data(withJSONObject: ["data": [String: String]()])
        let data = try await call(path: "/auth/v1/signup", method: "POST", body: body, authorized: false)
        return try makeSession(from: data)
    }

    private func refresh(_ token: String) async throws -> Session {
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": token])
        let data = try await call(path: "/auth/v1/token?grant_type=refresh_token", method: "POST", body: body, authorized: false)
        return try makeSession(from: data)
    }

    private func makeSession(from data: Data) throws -> Session {
        guard let r = try? JSONDecoder().decode(TokenResponse.self, from: data) else { throw BackendError.decoding }
        return Session(accessToken: r.access_token, refreshToken: r.refresh_token,
                       expiresAt: Date().addingTimeInterval(r.expires_in), userID: r.user.id)
    }

    // MARK: HTTP

    private func call(path: String, method: String, body: Data?, authorized: Bool) async throws -> Data {
        guard AppConfig.backendConfigured, let url = URL(string: AppConfig.supabaseURL + path) else {
            throw BackendError.notConfigured
        }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Public calls send only the apikey header, which works for both legacy anon keys and
        // the newer publishable keys; signed-in calls add the user's session token.
        if authorized {
            let s = try await validSession()
            request.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return data
        case 429: throw BackendError.rateLimited
        case 422: throw BackendError.tooShort
        default: throw BackendError.server(status)
        }
    }
}

/// Minimal keychain wrapper for the session tokens.
enum Keychain {
    private static let service = "com.keremsekerci.abovewater"

    static func read(_ key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func write(_ key: String, _ data: Data) {
        delete(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
