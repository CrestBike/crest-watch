import Foundation

enum Endpoint {
    static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var parts = URLComponents(string: trimmed.contains("://") ? trimmed : "http://" + trimmed),
              parts.scheme?.lowercased() == "http", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              (1...65535).contains(parts.port ?? 80) else { return nil }
        parts.scheme = "http"
        parts.host = host.lowercased()
        parts.path = ""
        if parts.port == 80 { parts.port = nil }
        return parts.url
    }
}
