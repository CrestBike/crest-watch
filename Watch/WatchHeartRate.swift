import Foundation
import HealthKit
import WatchKit

@MainActor
final class WatchHeartRate: NSObject, ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var bpm: Int?
    @Published private(set) var status = "未开启"

    var onSample: ((Int) -> Void)?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var lastSentAt: Date = .distantPast

    func toggle() {
        if active {
            stop()
        } else {
            Task { await start() }
        }
    }

    func start() async {
        guard !active else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            status = "当前设备不支持 HealthKit"
            return
        }
        guard let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            status = "无法初始化心率类型"
            return
        }

        status = "请求心率权限..."
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [hrType])
        } catch {
            status = "心率权限被拒绝"
            return
        }

        let config = HKWorkoutConfiguration()
        config.activityType = .cycling
        config.locationType = .indoor

        do {
            let workout = try HKWorkoutSession(healthStore: store, configuration: config)
            let liveBuilder = workout.associatedWorkoutBuilder()
            liveBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            workout.delegate = self
            liveBuilder.delegate = self
            session = workout
            builder = liveBuilder

            let now = Date()
            workout.startActivity(with: now)
            try await liveBuilder.beginCollection(at: now)
            active = true
            status = "采集中"
            WKInterfaceDevice.current().play(.start)
        } catch {
            status = "启动心率会话失败"
            cleanup()
        }
    }

    func stop() {
        guard active || session != nil else { return }
        let workout = session
        let liveBuilder = builder
        active = false
        bpm = nil
        status = "未开启"
        session = nil
        builder = nil
        WKInterfaceDevice.current().play(.stop)
        workout?.end()
        if let liveBuilder {
            Task {
                try? await liveBuilder.endCollection(at: Date())
                liveBuilder.discardWorkout()
            }
        }
    }

    private func cleanup() {
        session = nil
        builder = nil
        active = false
        bpm = nil
    }

    private func handleHeartRate(_ value: Double) {
        let rounded = Int(value.rounded())
        guard (25...250).contains(rounded) else { return }
        bpm = rounded
        status = "推送中"
        let now = Date()
        if now.timeIntervalSince(lastSentAt) >= 0.9 {
            lastSentAt = now
            onSample?(rounded)
        }
    }
}

extension WatchHeartRate: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState,
                                    date: Date) {
        if toState == .ended || toState == .stopped {
            Task { @MainActor [weak self] in
                self?.active = false
                self?.bpm = nil
                self?.status = "未开启"
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.status = "心率会话异常"
            self?.cleanup()
        }
    }
}

extension WatchHeartRate: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                                    didCollectDataOf collectedTypes: Set<HKSampleType>) {
        guard let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate),
              collectedTypes.contains(hrType),
              let stats = workoutBuilder.statistics(for: hrType),
              let quantity = stats.mostRecentQuantity() else { return }
        let unit = HKUnit.count().unitDivided(by: .minute())
        let value = quantity.doubleValue(for: unit)
        Task { @MainActor [weak self] in
            self?.handleHeartRate(value)
        }
    }
}
