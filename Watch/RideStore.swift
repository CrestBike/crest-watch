import SwiftUI
import WatchKit

@MainActor
final class RideStore: ObservableObject {
    @Published private(set) var address = UserDefaults.standard.string(forKey: "origin") ?? Endpoint.defaultAddress
    @Published private(set) var status = "待连接"
    @Published private(set) var online = false
    @Published private(set) var live: Sensors.Live?
    @Published private(set) var workout: Workout?
    @Published private(set) var ftp: Double?
    @Published private(set) var sending = false
    @Published private(set) var queued = 0
    @Published private(set) var inFlight = 0
    @Published var notice = ""
    @Published private(set) var workoutsList: [WorkoutSummary] = []
    @Published private(set) var activeWorkoutId = ""
    @Published private(set) var routesList: [RouteSummary] = []
    @Published private(set) var activeRouteId = ""
    @Published private(set) var catalogLoading = false
    @Published private(set) var catalogNotice = ""

    private var client: CrestClient?
    private var poll: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private var mutation = 0
    private var profileRevision: UInt64?
    private var sessionId: String?
    private var active = false
    private var needsPair = false

    var crownEnabled: Bool { online && workout?.freeERG == true && (!sending || inFlight != 0) }
    var preview: Int? { workout?.freeWatts.map { max(40, $0 + inFlight + queued) } }

    func foreground(_ value: Bool) {
        guard active != value else { return }
        active = value
        if active && !needsPair, let origin = Endpoint.parse(address) { connect(origin, code: "") }
        if !active { reset(); status = needsPair ? "需要配对" : "待连接" }
    }

    func configure(address text: String, code: String) -> Bool {
        guard let url = Endpoint.parse(text) else { notice = "请输入桌面端显示的 HTTP 地址。"; return false }
        guard code.isEmpty || (code.utf8.count == 4 && code.utf8.allSatisfy { (48...57).contains($0) })
        else { notice = "配对码为四位数字。"; return false }
        address = url.absoluteString
        UserDefaults.standard.set(address, forKey: "origin")
        needsPair = false
        connect(url, code: code)
        return true
    }

    private func reset() {
        poll?.cancel()
        client?.close()
        client = nil
        clearSnapshot()
        ftp = nil
        profileRevision = nil
        sending = false
        inFlight = 0
        mutation += 1
    }

    private func clearSnapshot() {
        online = false
        live = nil
        workout = nil
        sessionId = nil
        cancelTurns()
    }

    func cancelTurns() {
        debounce?.cancel()
        queued = 0
    }

    private func connect(_ url: URL, code: String) {
        reset()
        notice = ""
        status = code.isEmpty ? "连接中" : "配对中"
        let api = CrestClient(origin: url)
        client = api
        poll = Task {
            if !code.isEmpty {
                do { try await api.pair(code) }
                catch {
                    guard client === api, !Task.isCancelled else { return }
                    needsPair = true
                    status = "配对待确认"
                    notice = error.localizedDescription
                    return
                }
            }
            var delay = 1
            while client === api && !Task.isCancelled {
                let version = mutation
                do {
                    let sample = try await api.sensors()
                    guard client === api, !Task.isCancelled else { return }
                    guard version == mutation else { continue }
                    if !sending {
                        if sessionId != sample.recording.sessionId || workout?.workoutId != sample.workout.workoutId ||
                            !sample.workout.freeERG { cancelTurns() }
                        sessionId = sample.recording.sessionId
                        workout = sample.workout
                    }
                    live = sample.live
                    online = true
                    status = "已连接"
                    if let selectedId = sample.selectedWorkoutId {
                        activeWorkoutId = selectedId
                    }
                    if ftp == nil || sample.profileRevision != profileRevision {
                        let profile = try await api.profile()
                        guard client === api, !Task.isCancelled else { return }
                        ftp = profile.ftp
                        profileRevision = sample.profileRevision
                    }
                    if workoutsList.isEmpty && routesList.isEmpty && !catalogLoading {
                        refreshCatalog()
                    }
                    delay = 1
                } catch {
                    guard client === api, !Task.isCancelled else { return }
                    if handleAuth(error) { return }
                    clearSnapshot()
                    status = "重连中"
                    delay = min(8, delay * 2)
                }
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private func handleAuth(_ error: Error) -> Bool {
        guard case CrestError.http(401, _) = error else { return false }
        clearSnapshot()
        needsPair = true
        poll?.cancel()
        status = "需要配对"
        notice = "在桌面端查看配对码，然后打开手表连接页。"
        return true
    }

    func turn(_ steps: Int) {
        guard crownEnabled, steps != 0, let preview else { return }
        let next = min(65535, max(40, preview + 5 * steps))
        guard next != preview else { return }
        // Crest decodes the relative command as i16.
        queued = min(32765, max(-32765, queued + next - preview))
        WKInterfaceDevice.current().play(.click)
        scheduleTurns()
    }

    private func scheduleTurns() {
        debounce?.cancel()
        debounce = Task {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard crownEnabled, !sending, queued != 0 else { return }
            let delta = queued
            queued = 0
            send(Command(action: "adjust_target", delta_watts: delta))
        }
    }

    func send(_ command: Command) {
        guard active, online, !sending, let client, let workout else { return }
        switch command.action {
        case "adjust_target": guard workout.freeERG else { return }
        case "bias", "skip": guard workout.structured else { return }
        case "pause": guard workout.mode == "erg", workout.state == "running" else { return }
        case "resume": guard workout.mode == "erg", workout.state == "paused" else { return }
        default: return
        }
        if command.delta_watts == nil { cancelTurns() }
        inFlight = command.delta_watts ?? 0
        sending = true
        mutation += 1
        notice = ""
        Task {
            do {
                let snapshot = try await client.command(command)
                guard self.client === client else { return }
                self.workout = snapshot
            } catch {
                guard self.client === client else { return }
                // Relative commands may have reached the trainer. Never replay on reconnect.
                clearSnapshot()
                if !handleAuth(error) {
                    status = "重新同步"
                    notice = "请核对桌面状态。\(error.localizedDescription)"
                }
            }
            mutation += 1
            inFlight = 0
            sending = false
            if queued != 0 { scheduleTurns() }
        }
    }

    func refreshCatalog() {
        guard online, let client, !catalogLoading else { return }
        catalogLoading = true
        catalogNotice = ""
        Task {
            defer { catalogLoading = false }
            do {
                async let w = client.workouts()
                async let r = client.routes()
                let (wCat, rCat) = try await (w, r)
                guard self.client === client else { return }
                workoutsList = wCat.workouts
                activeWorkoutId = wCat.activeWorkoutId
                routesList = rCat.routes
                activeRouteId = rCat.activeRouteId
            } catch {
                guard self.client === client else { return }
                if !handleAuth(error) {
                    catalogNotice = error.localizedDescription
                }
            }
        }
    }

    func selectWorkout(_ id: String) {
        guard online, let client, workout?.busy != true else {
            catalogNotice = "骑行中无法切换课表"
            return
        }
        catalogNotice = ""
        Task {
            do {
                try await client.selectWorkout(id)
                guard self.client === client else { return }
                activeWorkoutId = id
                WKInterfaceDevice.current().play(.success)
            } catch {
                guard self.client === client else { return }
                if !handleAuth(error) {
                    catalogNotice = error.localizedDescription
                }
            }
        }
    }

    func selectRoute(_ id: String) {
        guard online, let client, workout?.busy != true else {
            catalogNotice = "骑行中无法切换路线"
            return
        }
        catalogNotice = ""
        Task {
            do {
                try await client.selectRoute(id)
                guard self.client === client else { return }
                activeRouteId = id
                WKInterfaceDevice.current().play(.success)
            } catch {
                guard self.client === client else { return }
                if !handleAuth(error) {
                    catalogNotice = error.localizedDescription
                }
            }
        }
    }

    func pushWatchHeartRate(_ bpm: Int) {
        guard online, let client else { return }
        Task {
            try? await client.pushHeartRate(bpm)
        }
    }
}
