import Foundation
import WatchConnectivity
import Combine

// Shares suggested desktop address (and optional one-time pairing code from QR scan) to the watch.
final class AddressLink: NSObject, WCSessionDelegate, ObservableObject {
    @Published private(set) var suggestion = ""
    @Published private(set) var suggestedCode = ""
    @Published private(set) var active = false

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func send(_ url: URL, code: String? = nil) throws {
        var payload: [String: Any] = [
            "desktop": url.absoluteString,
            "ts": Date().timeIntervalSince1970,
        ]
        if let code, Endpoint.isFourDigits(code) {
            payload["code"] = code
        }
        try WCSession.default.updateApplicationContext(payload)
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext
        DispatchQueue.main.async {
            self.active = state == .activated
            self.accept(context)
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        DispatchQueue.main.async { self.accept(context) }
    }

    private func accept(_ context: [String: Any]) {
        if let text = context["desktop"] as? String, let url = Endpoint.parse(text) {
            suggestion = url.absoluteString
        }
        if let code = context["code"] as? String, Endpoint.isFourDigits(code) {
            suggestedCode = code
        } else {
            suggestedCode = ""
        }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {
        DispatchQueue.main.async { self.active = false }
    }
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
