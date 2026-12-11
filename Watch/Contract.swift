import Foundation

struct Sensors: Decodable {
    struct Live: Decodable {
        let power: Double?
        let powerFresh: Bool
        let heartRate: Double?
        let heartFresh: Bool
        let cadence: Double?
    }
    struct Recording: Decodable { let sessionId: String }
    let live: Live
    let workout: Workout
    let recording: Recording
    let profileRevision: UInt64?
    let selectedWorkoutId: String?
}

struct Workout: Decodable {
    let mode: String?
    let state: String
    let duration: Int
    let stage: Int
    let workoutId: String?
    let stageName: String?
    let stageElapsed: Int?
    let stageDuration: Int?
    let target: Int?
    let riderTarget: Int?
    let freeWatts: Int?
    let biasPct: Int?

    var adjustable: Bool { mode == "erg" && ["running", "paused", "pedaling"].contains(state) }
    var freeERG: Bool { adjustable && duration == 0 && freeWatts != nil }
    var structured: Bool { adjustable && duration > 0 }
    var busy: Bool { ["connecting", "pedaling", "arming", "running", "paused", "stopping", "releasing"].contains(state) }
    var remaining: Int? {
        guard duration > 0, let stageElapsed, let stageDuration else { return nil }
        return max(0, stageDuration - stageElapsed)
    }
}

struct Profile: Decodable { let ftp: Double }
struct CommandReply: Decodable { let ok: Bool; let workout: Workout }

struct Command: Encodable {
    let action: String
    var delta_watts: Int? = nil
    var delta_pct: Int? = nil
}

struct WorkoutSummary: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let duration: Int
    let category: String?
}

struct WorkoutsCatalog: Decodable {
    let workouts: [WorkoutSummary]
    let activeWorkoutId: String
}

struct RouteSummary: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let distanceKm: Double
    let climbM: Double
}

struct RoutesCatalog: Decodable {
    let routes: [RouteSummary]
    let activeRouteId: String
}

struct HeartRatePush: Encodable {
    let bpm: Int
    let source: String
}

struct SelectWorkoutRequest: Encodable {
    let workoutId: String
}

struct SelectRouteRequest: Encodable {
    let routeId: String
}

enum Zones {
    static let colors = [0x94a3b8, 0x3b82b8, 0x2a9a7f, 0xd99223, 0xed6528, 0xd64545, 0x9c3437]
    static let limits = [0.55, 0.75, 0.90, 1.05, 1.20, 1.50]

    static func index(watts: Double?, ftp: Double?) -> Int? {
        guard let watts, let ftp else { return nil }
        let base = max(60, ftp.rounded())
        return limits.firstIndex { watts.rounded() <= (base * $0).rounded() } ?? 6
    }
}
