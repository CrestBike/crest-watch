import Foundation
import WatchConnectivity
import Combine

// Only the suggested desktop address crosses devices. The watch owns its session.
final class AddressLink: NSObject, WCSessionDelegate, ObservableObject {
    @Published private(set) var suggestion = ""
    @Published private(set) var active = false

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func send(_ url: URL) throws {
        try WCSession.default.updateApplicationContext(["desktop": url.absoluteString])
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
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {
        DispatchQueue.main.async { self.active = false }
    }
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
