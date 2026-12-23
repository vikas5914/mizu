import Foundation
import HealthKit

struct DetectedSleepSession: Sendable {
    let start: Date
    let end: Date
    let sourceName: String
}

struct DetectedWorkoutSummary: Sendable {
    let count: Int
    let totalMinutes: Int
    let latestEnd: Date
    let sourceName: String
}

final class HealthKitManager: Sendable {
    static let shared = HealthKitManager()

    private let healthStore = HKHealthStore()
    @MainActor private var observerQueriesStarted = false

    private init() {}

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func requestAuthorization() async -> Bool {
        guard isHealthDataAvailable else { return false }

        guard
            let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
            let waterType = HKObjectType.quantityType(forIdentifier: .dietaryWater)
        else {
            return false
        }

        let readTypes: Set<HKObjectType> = [
            sleepType,
            HKObjectType.workoutType(),
        ]
        let shareTypes: Set<HKSampleType> = [waterType]

        return await withCheckedContinuation { continuation in
            healthStore.requestAuthorization(toShare: shareTypes, read: readTypes) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    var canWriteWater: Bool {
        guard isHealthDataAvailable,
              let water = HKObjectType.quantityType(forIdentifier: .dietaryWater) else { return false }
        return healthStore.authorizationStatus(for: water) == .sharingAuthorized
    }

    @MainActor
    func startBackgroundObservers(onHealthUpdate: @escaping @Sendable () async -> Void) {
        guard isHealthDataAvailable, !observerQueriesStarted,
              let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return }

        observerQueriesStarted = true
        let types: [HKSampleType] = [sleepType, HKObjectType.workoutType()]
        for type in types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completionHandler, error in
                guard error == nil else {
                    completionHandler()
                    return
                }
                // HealthKit hands this callback to one task, but the SDK does not mark it Sendable.
                nonisolated(unsafe) let finish = completionHandler
                Task {
                    await onHealthUpdate()
                    finish()
                }
            }
            healthStore.execute(query)
            healthStore.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
        }
    }

    /// Reads the most recent finished sleep session (preferring WHOOP when multiple sources exist).
    /// Merges contiguous asleep chunks separated by <= 45 minutes into one sleep block.
    func fetchLatestSleepSession(lookbackHours: Double = 36) async -> DetectedSleepSession? {
        guard isHealthDataAvailable else { return nil }
        guard let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }

        let now = Date()
        let startDate = now.addingTimeInterval(-lookbackHours * 3600)
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: now, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: sleepType,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, results, _ in
                let categorySamples = (results as? [HKCategorySample]) ?? []
                continuation.resume(returning: categorySamples)
            }
            healthStore.execute(query)
        }

        let asleepValues: Set<Int> = [
            HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
        ]

        let asleepSamples = samples.filter { asleepValues.contains($0.value) && $0.endDate <= now }
        let bySource = Dictionary(grouping: asleepSamples) { $0.sourceRevision.source.bundleIdentifier }
        var sessions: [DetectedSleepSession] = []
        for sourceSamples in bySource.values {
            var blocks: [DetectedSleepSession] = []
            for sample in sourceSamples.sorted(by: { $0.startDate < $1.startDate }) {
                let name = sample.sourceRevision.source.name
                let label = name.localizedCaseInsensitiveContains("whoop") ? "WHOOP" : name
                if let last = blocks.last, sample.startDate.timeIntervalSince(last.end) <= 45 * 60 {
                    blocks[blocks.count - 1] = DetectedSleepSession(
                        start: last.start, end: max(last.end, sample.endDate), sourceName: label
                    )
                } else {
                    blocks.append(DetectedSleepSession(start: sample.startDate, end: sample.endDate, sourceName: label))
                }
            }
            sessions.append(contentsOf: blocks.filter { $0.end.timeIntervalSince($0.start) >= 3 * 3600 })
        }

        guard let latest = sessions.max(by: { $0.end < $1.end }) else { return nil }
        return sessions.filter { $0.sourceName == "WHOOP" && $0.end > latest.start }
            .max(by: { $0.end < $1.end }) ?? latest
    }

    /// Reads completed workouts since `cycleStart` (for example a gym session synced from WHOOP).
    func fetchWorkouts(since cycleStart: Date) async -> DetectedWorkoutSummary? {
        guard isHealthDataAvailable else { return nil }

        let now = Date()
        let predicate = HKQuery.predicateForSamples(withStart: cycleStart, end: now, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        let workouts: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: 20,
                sortDescriptors: [sort]
            ) { _, results, _ in
                continuation.resume(returning: (results as? [HKWorkout]) ?? [])
            }
            healthStore.execute(query)
        }

        let meaningful = workouts.filter { $0.duration >= 15 * 60 }
        guard let latest = meaningful.first else { return nil }

        let totalSeconds = meaningful.reduce(0.0) { $0 + $1.duration }
        let rawSource = latest.sourceRevision.source.name
        let sourceLabel = rawSource.localizedCaseInsensitiveContains("whoop") ? "WHOOP" : rawSource

        return DetectedWorkoutSummary(
            count: meaningful.count,
            totalMinutes: Int(totalSeconds / 60),
            latestEnd: latest.endDate,
            sourceName: sourceLabel
        )
    }

    /// Saves a logged water drink to Apple Health (Dietary Water).
    func saveWaterIntake(amountMl: Int, date: Date = Date()) async -> UUID? {
        guard canWriteWater, amountMl > 0,
              let waterType = HKObjectType.quantityType(forIdentifier: .dietaryWater) else { return nil }

        let quantity = HKQuantity(unit: HKUnit.literUnit(with: .milli), doubleValue: Double(amountMl))
        let sample = HKQuantitySample(type: waterType, quantity: quantity, start: date, end: date)
        do {
            try await healthStore.save(sample)
            return sample.uuid
        } catch {
            return nil
        }
    }

    func deleteWaterSample(uuid: UUID) async {
        guard isHealthDataAvailable,
              let waterType = HKObjectType.quantityType(forIdentifier: .dietaryWater) else { return }
        let predicate = HKQuery.predicateForObject(with: uuid)
        _ = try? await healthStore.deleteObjects(of: waterType, predicate: predicate)
    }
}
