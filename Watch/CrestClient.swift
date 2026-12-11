import Foundation

enum CrestError: LocalizedError {
    case http(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case let .http(code, message): return message.isEmpty ? "桌面端返回 HTTP \(code)" : message
        case .invalidResponse: return "桌面响应无法识别，请核对地址与 Crest 版本。"
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class CrestClient {
    let origin: URL
    private let session: URLSession
    private let jar = HTTPCookieStorage.shared
    private var cookieName: String { "crest_pair_\(origin.port ?? 80)" }

    init(origin: URL) {
        self.origin = origin
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    func close() { session.invalidateAndCancel() }

    private func request(_ path: String, body: Data? = nil) async throws -> Data {
        let url = origin.appendingPathComponent("api").appendingPathComponent(path)
        var req = URLRequest(url: url)
        req.httpShouldHandleCookies = false
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("zh-CN", forHTTPHeaderField: "Accept-Language")
        // Foundation cookies normally span ports. Crest's name scopes the session to its port.
        if let cookie = jar.cookies(for: url)?.first(where: {
            $0.name == cookieName && $0.domain.lowercased() == origin.host?.lowercased()
        }) {
            req.setValue(HTTPCookie.requestHeaderFields(with: [cookie])["Cookie"], forHTTPHeaderField: "Cookie")
        }
        if let body {
            req.httpMethod = "POST"
            req.httpBody = body
            req.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw CrestError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            struct Failure: Decodable { let message: String }
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.message ?? ""
            throw CrestError.http(http.statusCode, message)
        }
        if let field = http.value(forHTTPHeaderField: "Set-Cookie") {
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": field], for: url)
                where cookie.name == cookieName && cookie.isHTTPOnly && cookie.domain.lowercased() == origin.host?.lowercased() {
                jar.setCookie(cookie)
            }
        }
        return data
    }

    func pair(_ code: String) async throws {
        _ = try await request("pair", body: JSONEncoder().encode(["code": code]))
    }

    func sensors() async throws -> Sensors {
        try await JSONDecoder().decode(Sensors.self, from: request("sensors"))
    }

    func profile() async throws -> Profile {
        try await JSONDecoder().decode(Profile.self, from: request("profile"))
    }

    func command(_ command: Command) async throws -> Workout {
        let data = try await request("workout/command", body: JSONEncoder().encode(command))
        let reply = try JSONDecoder().decode(CommandReply.self, from: data)
        guard reply.ok else { throw CrestError.invalidResponse }
        return reply.workout
    }
}
