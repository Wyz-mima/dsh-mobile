import Foundation
import CoreLocation
import UIKit

// MARK: - 数据模型（全部带 LI 前缀，避免与工程内类型重名）

/// 地点分类
enum LIPlaceCategory: String, Codable, CaseIterable, Identifiable, Hashable {
    case home = "家"
    case company = "公司"
    case custom = "自定义"

    var id: String { rawValue }
}

/// 收藏地点
struct LIPlace: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var latitude: Double
    var longitude: Double
    var note: String
    var category: LIPlaceCategory
    var createdAt: Date
}

/// 围栏事件类型
enum LIEventType: String, Codable, Hashable {
    case enter = "进入"
    case exit = "离开"
}

/// 围栏事件日志
struct LIEvent: Codable, Identifiable, Hashable {
    var id: UUID
    var placeName: String
    var type: LIEventType
    var date: Date
}

/// 地点搜索历史
struct LISearchRecord: Codable, Identifiable, Hashable {
    var id: UUID
    var keyword: String
    var date: Date
}

/// 地理围栏配置（id 由 placeID 派生，保证一个地点最多一条围栏）
struct LIGeofence: Codable, Identifiable, Hashable {
    var placeID: UUID
    var radius: Double
    var isEnabled: Bool

    var id: UUID { placeID }
}

// MARK: - 核心状态管理

final class LocationIntelligenceCore: NSObject, ObservableObject, CLLocationManagerDelegate {

    private enum StorageKey {
        static let places = "LI_places"
        static let events = "LI_events"
        static let searchHistory = "LI_searchHistory"
        static let geofences = "LI_geofences"
        static let defaultRadius = "LI_defaultRadius"
    }

    private let geofenceIdentifierPrefix = "LI_geofence_"
    private let locationManager = CLLocationManager()
    private let defaults = UserDefaults.standard

    // MARK: 对外状态
    @Published var places: [LIPlace] = []
    @Published var events: [LIEvent] = []
    @Published var searchHistory: [LISearchRecord] = []
    @Published var geofences: [LIGeofence] = []
    @Published var currentLocation: CLLocation?
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var locationErrorMessage: String?
    @Published var isUpdatingLocation: Bool = false
    @Published var defaultRadius: Double = 100

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        authorizationStatus = locationManager.authorizationStatus
        loadAll()
        syncGeofences()
    }

    // MARK: - 权限描述

    var authorizationDescription: String {
        switch authorizationStatus {
        case .notDetermined:
            return "尚未决定"
        case .restricted:
            return "受限制"
        case .denied:
            return "已拒绝"
        case .authorizedWhenInUse:
            return "使用时允许"
        case .authorizedAlways:
            return "始终允许"
        case .authorized:
            return "已授权"
        @unknown default:
            return "未知状态"
        }
    }

    var canUseGeofence: Bool {
        switch authorizationStatus {
        case .authorizedAlways, .authorized:
            return true
        default:
            return false
        }
    }

    func requestWhenInUseAuthorization() {
        locationManager.requestWhenInUseAuthorization()
    }

    func requestAlwaysAuthorization() {
        locationManager.requestAlwaysAuthorization()
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    // MARK: - 当前定位

    func refreshLocation() {
        guard CLLocationManager.locationServicesEnabled() else {
            locationErrorMessage = "系统定位服务未开启，请在系统设置中打开"
            return
        }
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            locationErrorMessage = "定位权限被拒绝，请在系统设置中开启"
        case .authorizedWhenInUse, .authorizedAlways, .authorized:
            isUpdatingLocation = true
            locationErrorMessage = nil
            locationManager.requestLocation()
        @unknown default:
            break
        }
    }

    // MARK: - 地点增删改

    func addPlace(name: String, latitude: Double, longitude: Double, note: String, category: LIPlaceCategory) {
        let place = LIPlace(
            id: UUID(),
            name: name,
            latitude: latitude,
            longitude: longitude,
            note: note,
            category: category,
            createdAt: Date()
        )
        places.append(place)
        savePlaces()
    }

    func deletePlace(_ place: LIPlace) {
        places.removeAll { $0.id == place.id }
        geofences.removeAll { $0.placeID == place.id }
        stopMonitoring(placeID: place.id)
        savePlaces()
        saveGeofences()
    }

    // MARK: - 地理围栏

    func isGeofenceEnabled(for place: LIPlace) -> Bool {
        return geofences.first(where: { $0.placeID == place.id })?.isEnabled ?? false
    }

    func setGeofence(enabled: Bool, for place: LIPlace) {
        if let index = geofences.firstIndex(where: { $0.placeID == place.id }) {
            geofences[index].isEnabled = enabled
        } else if enabled {
            geofences.append(LIGeofence(placeID: place.id, radius: defaultRadius, isEnabled: true))
        }
        saveGeofences()
        syncGeofences()
    }

    /// 修改全局默认半径，并同步更新所有已启用的围栏
    func setDefaultRadius(_ radius: Double) {
        let clamped = max(50, min(1000, radius))
        defaultRadius = clamped
        for index in geofences.indices {
            geofences[index].radius = clamped
        }
        defaults.set(clamped, forKey: StorageKey.defaultRadius)
        saveGeofences()
        syncGeofences()
    }

    /// 按当前 places/geofences 重新注册系统围栏（幂等）
    func syncGeofences() {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }

        for region in locationManager.monitoredRegions {
            if region.identifier.hasPrefix(geofenceIdentifierPrefix) {
                locationManager.stopMonitoring(for: region)
            }
        }

        for fence in geofences where fence.isEnabled {
            guard let place = places.first(where: { $0.id == fence.placeID }) else { continue }
            let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            let identifier = geofenceIdentifierPrefix + place.id.uuidString
            let region = CLCircularRegion(center: center, radius: fence.radius, identifier: identifier)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            if region.radius <= locationManager.maximumRegionMonitoringDistance {
                locationManager.startMonitoring(for: region)
            }
        }
    }

    private func stopMonitoring(placeID: UUID) {
        let identifier = geofenceIdentifierPrefix + placeID.uuidString
        if let region = locationManager.monitoredRegions.first(where: { $0.identifier == identifier }) {
            locationManager.stopMonitoring(for: region)
        }
    }

    private func placeID(fromRegionIdentifier identifier: String) -> UUID? {
        guard identifier.hasPrefix(geofenceIdentifierPrefix) else { return nil }
        let raw = String(identifier.dropFirst(geofenceIdentifierPrefix.count))
        return UUID(uuidString: raw)
    }

    // MARK: - 距离计算

    func distance(from first: LIPlace, to second: LIPlace) -> CLLocationDistance {
        let a = CLLocation(latitude: first.latitude, longitude: first.longitude)
        let b = CLLocation(latitude: second.latitude, longitude: second.longitude)
        return a.distance(from: b)
    }

    func distance(firstID: UUID?, secondID: UUID?) -> CLLocationDistance? {
        guard let firstID = firstID, let secondID = secondID,
              let first = places.first(where: { $0.id == firstID }),
              let second = places.first(where: { $0.id == secondID }) else { return nil }
        return distance(from: first, to: second)
    }

    func distanceFromCurrent(to place: LIPlace) -> CLLocationDistance? {
        guard let current = currentLocation else { return nil }
        let target = CLLocation(latitude: place.latitude, longitude: place.longitude)
        return current.distance(from: target)
    }

    // MARK: - 搜索历史

    func addSearchRecord(keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchHistory.removeAll { $0.keyword.caseInsensitiveCompare(trimmed) == .orderedSame }
        let record = LISearchRecord(id: UUID(), keyword: trimmed, date: Date())
        searchHistory.insert(record, at: 0)
        if searchHistory.count > 50 {
            searchHistory = Array(searchHistory.prefix(50))
        }
        saveSearchHistory()
    }

    func clearSearchHistory() {
        searchHistory.removeAll()
        saveSearchHistory()
    }

    // MARK: - 事件日志

    func clearEvents() {
        events.removeAll()
        saveEvents()
    }

    private func appendEvent(placeName: String, type: LIEventType) {
        let event = LIEvent(id: UUID(), placeName: placeName, type: type, date: Date())
        events.insert(event, at: 0)
        if events.count > 100 {
            events = Array(events.prefix(100))
        }
        saveEvents()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.currentLocation = location
            self.isUpdatingLocation = false
            self.locationErrorMessage = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.isUpdatingLocation = false
            self.locationErrorMessage = "定位失败：\(error.localizedDescription)"
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.authorizationStatus = manager.authorizationStatus
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways, .authorized:
                self.locationErrorMessage = nil
                self.syncGeofences()
            default:
                break
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        handleRegionEvent(region: region, type: .enter)
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        handleRegionEvent(region: region, type: .exit)
    }

    private func handleRegionEvent(region: CLRegion, type: LIEventType) {
        guard let placeID = placeID(fromRegionIdentifier: region.identifier) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard let place = self.places.first(where: { $0.id == placeID }) else { return }
            self.appendEvent(placeName: place.name, type: type)
        }
    }

    // MARK: - 本地持久化（UserDefaults + JSON）

    private func loadAll() {
        if let data = defaults.data(forKey: StorageKey.places),
           let decoded = try? JSONDecoder().decode([LIPlace].self, from: data) {
            places = decoded
        }
        if let data = defaults.data(forKey: StorageKey.events),
           let decoded = try? JSONDecoder().decode([LIEvent].self, from: data) {
            events = decoded
        }
        if let data = defaults.data(forKey: StorageKey.searchHistory),
           let decoded = try? JSONDecoder().decode([LISearchRecord].self, from: data) {
            searchHistory = decoded
        }
        if let data = defaults.data(forKey: StorageKey.geofences),
           let decoded = try? JSONDecoder().decode([LIGeofence].self, from: data) {
            geofences = decoded
        }
        if defaults.object(forKey: StorageKey.defaultRadius) != nil {
            defaultRadius = defaults.double(forKey: StorageKey.defaultRadius)
        }
    }

    private func savePlaces() {
        guard let data = try? JSONEncoder().encode(places) else { return }
        defaults.set(data, forKey: StorageKey.places)
    }

    private func saveEvents() {
        guard let data = try? JSONEncoder().encode(events) else { return }
        defaults.set(data, forKey: StorageKey.events)
    }

    private func saveSearchHistory() {
        guard let data = try? JSONEncoder().encode(searchHistory) else { return }
        defaults.set(data, forKey: StorageKey.searchHistory)
    }

    private func saveGeofences() {
        guard let data = try? JSONEncoder().encode(geofences) else { return }
        defaults.set(data, forKey: StorageKey.geofences)
    }
}
