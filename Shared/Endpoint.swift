import Foundation

struct PairingPayload: Equatable {
    let origin: URL
    let code: String?
}

enum Endpoint {
    static let defaultAddress = "http://crest-pc.local:8765"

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

    static func parsePairing(_ text: String) -> PairingPayload? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let plain = parse(trimmed) {
            return PairingPayload(origin: plain, code: nil)
        }
        guard var parts = URLComponents(string: trimmed.contains("://") ? trimmed : "http://" + trimmed),
              parts.scheme?.lowercased() == "http", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.path.isEmpty || parts.path == "/" || parts.path == "/pair",
              (1...65535).contains(parts.port ?? 80) else { return nil }

        var code: String?
        if let fragment = parts.fragment {
            for pair in fragment.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                if kv.count == 2, kv[0] == "code" {
                    let value = String(kv[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if isFourDigits(value) { code = value }
                }
            }
        }
        if code == nil, let items = parts.queryItems {
            if let value = items.first(where: { $0.name == "code" })?.value, isFourDigits(value) {
                code = value
            }
        }

        parts.scheme = "http"
        parts.host = host.lowercased()
        parts.path = ""
        parts.query = nil
        parts.fragment = nil
        if parts.port == 80 { parts.port = nil }
        guard let origin = parts.url else { return nil }
        return PairingPayload(origin: origin, code: code)
    }

    static func isFourDigits(_ text: String) -> Bool {
        text.utf8.count == 4 && text.utf8.allSatisfy { (48...57).contains($0) }
    }
}
