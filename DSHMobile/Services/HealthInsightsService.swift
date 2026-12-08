//
//  HealthInsightsService.swift
//  DSHMobile
//
//  HealthKit 读取服务与值类型（round4 / health_insights）。
//  仅用 Foundation / HealthKit；iOS 17+，Swift 5.9；零第三方依赖。
//  所有查询结果先转成值类型再回传，UI 侧统一在 @MainActor 更新。
//  不使用 iOS 26 API，不使用玻璃效果。
//

import Foundation
import HealthKit

// MARK: - 错误类型

// 注意：不用 Result<T, String>——String 不遵循 Error，会直接编译失败。
// 改用自定义 LocalizedError，localizedDescription 天然是 String。
enum HealthInsError: LocalizedError {
    case unavailable
    case unsupported
    case queryFailed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "此设备无法访问健康数据（模拟器为空属正常现象）"
        case .unsupported:
            return "当前系统不支持所需的健康数据类型"
        case .queryFailed(let detail):
            return "读取健康数据失败：\(detail)"
        }
    }
}

typealias HealthInsResult<Value> = Result<Value, HealthInsError>

// MARK: - 值类型

struct HealthInsDayPoint: Identifiable, Sendable {
    let date: Date
    let value: Double

    var id: Date { date }

    var weekdayLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }
}

struct HealthInsSummary: Sendable {
    var steps: [HealthInsDayPoint] = []
    var heartRate: [HealthInsDayPoint] = []
    var sleepHours: [HealthInsDayPoint] = []

    var stepsToday: Double {
        steps.max { $0.date < $1.date }?.value ?? 0
    }

    var heartRateAverage: Double {
        let valid = heartRate.filter { $0.value > 0 }
        guard !valid.isEmpty else { return 0 }
        return valid.reduce(0, +) / Double(valid.count)
    }

    var sleepLastNight: Double {
        sleepHours.max { $0.date < $1.date }?.value ?? 0
    }

    var hasAnyData: Bool {
        !steps.isEmpty || !heartRate.isEmpty || !sleepHours.isEmpty
    }
}

// MARK: - 查询服务

final class HealthInsightsService {
    static let shared = HealthInsightsService()

    private let store = HKHealthStore()

    private init() {}

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    // MARK: 读取授权

    func requestReadAuthorization() async -> HealthInsResult<Bool> {
        guard isHealthDataAvailable else { return .failure(.unavailable) }

        var readTypes: Set<HKObjectType> = []
        if let steps = HKQuantityType.quantityType(forIdentifier: .stepCount) {
            readTypes.insert(steps)
        }
        if let heart = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            readTypes.insert(heart)
        }
        if let sleep = HKCategoryType(forIdentifier: .sleepAnalysis) {
            readTypes.insert(sleep)
        }
        guard !readTypes.isEmpty else { return .failure(.unsupported) }

        return await withCheckedContinuation { continuation in
            store.requestAuthorization(toShare: nil, read: readTypes) { granted, error in
                if let error = error {
                    continuation.resume(returning: .failure(.queryFailed(error.localizedDescription)))
                } else {
                    continuation.resume(returning: .success(granted))
                }
            }
        }
    }

    // MARK: 近 7 天步数（按天累计）

    func fetchDailySteps() async -> HealthInsResult<[HealthInsDayPoint]> {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else {
            return .failure(.unsupported)
        }
        let range = lastSevenDays()
        let predicate = HKQuery.predicateForSamples(
            withStart: range.start,
            end: range.end,
            options: [.strictStartDate]
        )

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: [.cumulativeSum],
                anchorDate: range.start,
                intervalComponents: DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, error in
                if let error = error {
                    continuation.resume(returning: .failure(.queryFailed(error.localizedDescription)))
                    return
                }
                var points: [HealthInsDayPoint] = []
                collection?.enumerateStatistics(from: range.start, to: range.end) { statistics, _ in
                    let steps = statistics.sumQuantity()?.doubleValue(for: HKUnit.count()) ?? 0
                    points.append(HealthInsDayPoint(date: statistics.startDate, value: steps))
                }
                continuation.resume(returning: .success(points.sorted { $0.date < $1.date }))
            }
            self.store.execute(query)
        }
    }

    // MARK: 近 7 天心率（按天平均）

    func fetchDailyHeartRate() async -> HealthInsResult<[HealthInsDayPoint]> {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            return .failure(.unsupported)
        }
        let range = lastSevenDays()
        let predicate = HKQuery.predicateForSamples(
            withStart: range.start,
            end: range.end,
            options: [.strictStartDate]
        )
        let unit = HKUnit.count().unitDivided(by: HKUnit.minute())

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(returning: .failure(.queryFailed(error.localizedDescription)))
                    return
                }
                let quantities = (samples as? [HKQuantitySample]) ?? []
                let calendar = Calendar.current
                var grouped: [Date: [Double]] = [:]
                for sample in quantities {
                    let bpm = sample.quantity.doubleValue(for: unit)
                    guard bpm > 0 else { continue }
                    let day = calendar.startOfDay(for: sample.startDate)
                    grouped[day, default: []].append(bpm)
                }
                let points = grouped.keys.sorted().map { day -> HealthInsDayPoint in
                    let values = grouped[day] ?? []
                    let average = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
                    return HealthInsDayPoint(date: day, value: average)
                }
                continuation.resume(returning: .success(points))
            }
            self.store.execute(query)
        }
    }

    // MARK: 近 7 天睡眠时长（小时，归到醒来当天）

    func fetchDailySleepHours() async -> HealthInsResult<[HealthInsDayPoint]> {
        guard let type = HKCategoryType(forIdentifier: .sleepAnalysis) else {
            return .failure(.unsupported)
        }
        let range = lastSevenDays()
        let predicate = HKQuery.predicateForSamples(
            withStart: range.start,
            end: range.end,
            options: [.strictStartDate]
        )
        // 1 = 旧版 asleep；3/4/5 = REM/Core/Deep（iOS 16+）。
        // 用 rawValue 比较，既兼容旧样本，也避免弃用告警。
        let asleepValues: Set<Int> = [
            1,
            HKCategoryValueSleepAnalysis.asleepREM.rawValue,
            HKCategoryValueSleepAnalysis.asleepCore.rawValue,
            HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
        ]

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error = error {
                    continuation.resume(returning: .failure(.queryFailed(error.localizedDescription)))
                    return
                }
                let categorySamples = (samples as? [HKCategorySample]) ?? []
                let calendar = Calendar.current
                var grouped: [Date: Double] = [:]
                for sample in categorySamples {
                    guard asleepValues.contains(sample.value) else { continue }
                    let hours = sample.endDate.timeIntervalSince(sample.startDate) / 3600
                    guard hours > 0, hours < 24 else { continue }
                    let day = calendar.startOfDay(for: sample.endDate)
                    grouped[day, default: 0] += hours
                }
                let points = grouped.keys.sorted().map { day in
                    HealthInsDayPoint(date: day, value: grouped[day] ?? 0)
                }
                continuation.resume(returning: .success(points))
            }
            self.store.execute(query)
        }
    }

    // MARK: 汇总

    func fetchSummary() async -> HealthInsResult<HealthInsSummary> {
        guard isHealthDataAvailable else { return .failure(.unavailable) }

        let steps = await fetchDailySteps()
        let heart = await fetchDailyHeartRate()
        let sleep = await fetchDailySleepHours()

        var summary = HealthInsSummary()
        var failures: [String] = []
        switch steps {
        case .success(let value): summary.steps = value
        case .failure(let error): failures.append(error.localizedDescription)
        }
        switch heart {
        case .success(let value): summary.heartRate = value
        case .failure(let error): failures.append(error.localizedDescription)
        }
        switch sleep {
        case .success(let value): summary.sleepHours = value
        case .failure(let error): failures.append(error.localizedDescription)
        }

        // 三项全失败才判失败；部分失败仍展示已拿到的数据。
        if failures.count == 3 {
            return .failure(.queryFailed(failures.first ?? "未知错误"))
        }
        return .success(summary)
    }

    // MARK: 工具

    private func lastSevenDays() -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        return (start, Date())
    }
}
