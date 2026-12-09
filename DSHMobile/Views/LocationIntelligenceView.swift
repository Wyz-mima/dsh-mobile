import SwiftUI
import Foundation
import CoreLocation

// MARK: - 主视图（可无参初始化：LocationIntelligenceView()）

struct LocationIntelligenceView: View {
    @StateObject private var core = LocationIntelligenceCore()
    @State private var showingAddPlace: Bool = false
    @State private var showingPermissionGuide: Bool = false
    @State private var searchText: String = ""
    @State private var firstPlaceID: UUID?
    @State private var secondPlaceID: UUID?

    var body: some View {
        TabView {
            NavigationStack {
                placesTab
                    .navigationTitle("我的地点")
                    .navigationBarTitleDisplayMode(.large)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                showingAddPlace = true
                            } label: {
                                Image(systemName: "plus")
                            }
                        }
                    }
            }
            .tabItem {
                Label("地点", systemImage: "map")
            }

            NavigationStack {
                toolsTab
                    .navigationTitle("工具栏")
            }
            .tabItem {
                Label("工具", systemImage: "ruler")
            }

            NavigationStack {
                eventsTab
                    .navigationTitle("围栏事件")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("清空") {
                                core.clearEvents()
                            }
                            .disabled(core.events.isEmpty)
                        }
                    }
            }
            .tabItem {
                Label("事件", systemImage: "clock")
            }
        }
        .sheet(isPresented: $showingAddPlace) {
            LIAddPlaceView(core: core)
        }
        .sheet(isPresented: $showingPermissionGuide) {
            LIPermissionGuideView(core: core)
        }
        .onAppear {
            core.syncGeofences()
            core.refreshLocation()
        }
    }

    // MARK: - 地点页

    private var placesTab: some View {
        List {
            Section("定位状态") {
                HStack {
                    Label(core.authorizationDescription, systemImage: "location.fill")
                    Spacer()
                    Button("权限说明") {
                        showingPermissionGuide = true
                    }
                    .buttonStyle(.borderless)
                }
                if let error = core.locationErrorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                currentLocationRow
                Button {
                    core.refreshLocation()
                } label: {
                    HStack {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        if core.isUpdatingLocation {
                            ProgressView()
                        } else {
                            Text("刷新当前位置")
                        }
                    }
                }
            }

            Section("搜索地点") {
                TextField("输入名称或备注搜索", text: $searchText)
                    .onSubmit {
                        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !keyword.isEmpty {
                            core.addSearchRecord(keyword: keyword)
                        }
                    }
                if let latest = core.searchHistory.first {
                    HStack {
                        Text("最近搜索：\(latest.keyword)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("清除") {
                            core.clearSearchHistory()
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            Section("收藏地点（\(core.places.count)）") {
                if core.places.isEmpty {
                    emptyPlacesView
                } else {
                    ForEach(filteredPlaces) { place in
                        placeRow(place)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var currentLocationRow: some View {
        if let location = core.currentLocation {
            VStack(alignment: .leading, spacing: 4) {
                Text("当前位置")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(format: "纬度 %.6f，经度 %.6f", location.coordinate.latitude, location.coordinate.longitude))
                    .font(.system(.body, design: .monospaced))
                Text("精度 ±\(Int(max(0, location.horizontalAccuracy))) 米")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("当前位置：尚未获取")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var emptyPlacesView: some View {
        VStack(spacing: 8) {
            Image(systemName: "map")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text("还没有收藏地点")
                .font(.headline)
            Text("点击右上角 + 添加家、公司或常用地点")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private var filteredPlaces: [LIPlace] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty { return core.places }
        return core.places.filter { place in
            place.name.localizedCaseInsensitiveContains(keyword)
                || place.note.localizedCaseInsensitiveContains(keyword)
                || place.category.rawValue.localizedCaseInsensitiveContains(keyword)
        }
    }

    private func placeRow(_ place: LIPlace) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Image(systemName: categoryIcon(place.category))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(place.name)
                            .font(.headline)
                        Text(place.category.rawValue)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12))
                            .clipShape(Capsule())
                    }
                    Text(String(format: "%.6f, %.6f", place.latitude, place.longitude))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !place.note.isEmpty {
                        Text(place.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let distance = core.distanceFromCurrent(to: place) {
                        Text("距当前位置 \(formatDistance(distance))")
                            .font(.caption2)
                            .foregroundStyle(.green)
                    }
                }
                Spacer()
            }
            Toggle(isOn: geofenceBinding(for: place)) {
                Text("地理围栏（\(Int(core.defaultRadius)) 米）")
                    .font(.caption)
            }
            .toggleStyle(.switch)
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                core.deletePlace(place)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func categoryIcon(_ category: LIPlaceCategory) -> String {
        switch category {
        case .home:
            return "house.fill"
        case .company:
            return "building.2.fill"
        case .custom:
            return "mappin.circle.fill"
        }
    }

    private func geofenceBinding(for place: LIPlace) -> Binding<Bool> {
        return Binding<Bool>(
            get: {
                return core.isGeofenceEnabled(for: place)
            },
            set: { (newValue: Bool) in
                core.setGeofence(enabled: newValue, for: place)
            }
        )
    }

    // MARK: - 工具页

    private var toolsTab: some View {
        List {
            Section("围栏设置") {
                Stepper(value: Binding<Double>(
                    get: {
                        return core.defaultRadius
                    },
                    set: { (newValue: Double) in
                        core.setDefaultRadius(newValue)
                    }
                ), in: 50...1000, step: 50) {
                    HStack {
                        Text("围栏半径")
                        Spacer()
                        Text("\(Int(core.defaultRadius)) 米")
                            .foregroundStyle(.secondary)
                    }
                }
                Text("地理围栏进入/离开事件需要「始终允许」定位权限；同时生效的围栏最多 20 个，由系统限制。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("两点距离") {
                Picker("起点", selection: $firstPlaceID) {
                    Text("请选择").tag(Optional<UUID>.none)
                    ForEach(core.places) { place in
                        Text(place.name).tag(Optional(place.id))
                    }
                }
                Picker("终点", selection: $secondPlaceID) {
                    Text("请选择").tag(Optional<UUID>.none)
                    ForEach(core.places) { place in
                        Text(place.name).tag(Optional(place.id))
                    }
                }
                HStack {
                    Text("直线距离")
                    Spacer()
                    if let distance = core.distance(firstID: firstPlaceID, secondID: secondPlaceID) {
                        Text(formatDistance(distance))
                            .foregroundStyle(.blue)
                    } else {
                        Text("请选择两个地点")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("搜索历史（\(core.searchHistory.count)）") {
                if core.searchHistory.isEmpty {
                    Text("暂无搜索记录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(core.searchHistory) { record in
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            Text(record.keyword)
                            Spacer()
                            Text(record.date, style: .time)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button("清空搜索历史") {
                        core.clearSearchHistory()
                    }
                    .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - 事件页

    private var eventsTab: some View {
        List {
            if core.events.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("暂无围栏事件")
                        .font(.headline)
                    Text("开启地点围栏后，进入或离开时会自动记录在这里")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                ForEach(core.events) { event in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: event.type == .enter ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                            .foregroundStyle(event.type == .enter ? .green : .orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(event.type.rawValue)「\(event.placeName)」")
                                .font(.body)
                            HStack(spacing: 8) {
                                Text(event.date, style: .date)
                                Text(event.date, style: .time)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func formatDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return String(format: "%.0f 米", meters)
        }
        return String(format: "%.2f 公里", meters / 1000.0)
    }
}

// MARK: - 添加地点表单

private struct LIAddPlaceView: View {
    @ObservedObject var core: LocationIntelligenceCore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var category: LIPlaceCategory = .custom
    @State private var latitudeText: String = ""
    @State private var longitudeText: String = ""
    @State private var note: String = ""
    @State private var errorMessage: String = ""

    init(core: LocationIntelligenceCore) {
        self._core = ObservedObject(wrappedValue: core)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("地点名称（必填）", text: $name)
                    Picker("类型", selection: $category) {
                        ForEach(LIPlaceCategory.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    TextField("备注（选填）", text: $note)
                }

                Section("经纬度") {
                    TextField("纬度，例如 39.904200", text: $latitudeText)
                        .keyboardType(.decimalPad)
                    TextField("经度，例如 116.407396", text: $longitudeText)
                        .keyboardType(.decimalPad)
                    Button {
                        useCurrentLocation()
                    } label: {
                        Label("使用当前位置填充", systemImage: "location")
                    }
                    .disabled(core.currentLocation == nil)
                }

                if !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("添加地点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                }
            }
        }
    }

    private func useCurrentLocation() {
        guard let location = core.currentLocation else { return }
        latitudeText = String(format: "%.6f", location.coordinate.latitude)
        longitudeText = String(format: "%.6f", location.coordinate.longitude)
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "请输入地点名称"
            return
        }
        guard let latitude = Double(latitudeText), latitude >= -90, latitude <= 90,
              let longitude = Double(longitudeText), longitude >= -180, longitude <= 180 else {
            errorMessage = "请输入有效的经纬度（纬度 -90~90，经度 -180~180）"
            return
        }
        core.addPlace(
            name: trimmedName,
            latitude: latitude,
            longitude: longitude,
            note: note,
            category: category
        )
        dismiss()
    }
}

// MARK: - 权限引导

private struct LIPermissionGuideView: View {
    @ObservedObject var core: LocationIntelligenceCore
    @Environment(\.dismiss) private var dismiss

    init(core: LocationIntelligenceCore) {
        self._core = ObservedObject(wrappedValue: core)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("当前状态") {
                    Label(core.authorizationDescription, systemImage: "location.fill")
                    if let error = core.locationErrorMessage {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                Section("开启步骤") {
                    Text("1. 首次使用时，在系统弹窗中选择「使用 App 期间」或「始终」允许定位。")
                    Text("2. 地理围栏进入/离开事件需要「始终允许」定位权限。")
                    Text("3. 若已拒绝，可点击「打开系统设置」，在「位置」中手动改为「始终」。")
                }

                Section("操作") {
                    Button("请求「使用期间」权限") {
                        core.requestWhenInUseAuthorization()
                    }
                    Button("请求「始终」权限") {
                        core.requestAlwaysAuthorization()
                    }
                    Button("打开系统设置") {
                        core.openAppSettings()
                    }
                    Button("刷新当前位置") {
                        core.refreshLocation()
                    }
                }

                Section("说明") {
                    Text("所有地点、围栏与事件日志仅保存在本机，不会上传服务器。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("定位权限引导")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }
}
