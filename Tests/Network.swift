import Foundation

@main
struct NetworkChecks {
    @MainActor static func main() async throws {
        let url = URL(string: CommandLine.arguments[1])!
        let api = CrestClient(origin: url)
        do {
            _ = try await api.sensors()
            fatalError("Expected an unpaired request to fail")
        } catch CrestError.http(401, _) {}
        try await api.pair("0123")
        let sample = try await api.sensors()
        precondition(sample.workout.freeERG)
        let ftp = try await api.profile().ftp
        precondition(ftp == 201)
        let adjusted = try await api.command(Command(action: "adjust_target", delta_watts: 15))
        precondition(adjusted.freeWatts == 145)
        api.close()
        // A fresh client must pick up the port-specific, renewed HttpOnly cookie.
        let next = CrestClient(origin: url)
        defer { next.close() }
        let paused = try await next.command(Command(action: "pause"))
        precondition(paused.state == "paused")
        print("Pairing, cookie renewal, telemetry and relative commands passed")
    }
}
