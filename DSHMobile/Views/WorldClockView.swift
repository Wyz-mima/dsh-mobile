import SwiftUI

// MARK: - 主视图
struct WorldClockView: View {
    @StateObject private var core = WorldClockCore()
    @State private var timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @State private var query = ""

    private var searchResults: [WorldCity] {
        core.searchResults(for: query)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if core.visibleCities.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "globe")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("暂无城市").foregroundStyle(.secondary)
                            Button("恢复默认城市") { core.resetDefaults() }
                                .buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }

                    ForEach(core.visibleCities) { city in
                        CityCardView(city: city, date: core.currentDate, core: core)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowBackground(Color.clear)
                    }
                    .onMove { source, destination in
                        if !core.onlyFavorites {
                            core.moveCities(from: source, to: destination)
                        }
                    }
                    .onDelete { offsets in
                        core.removeVisible(at: offsets)
                    }
                } header: {
                    HStack {
                        Label("我的城市", systemImage: "clock")
                        Spacer()
                        Text("\(core.visibleCities.count) 个")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    ConverterPanel(core: core)
                } header: {
                    Label("时区换算", systemImage: "arrow.left.arrow.right")
                }

                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("搜索城市、地区或时区…", text: $query)
                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if searchResults.isEmpty {
                        Text("没有找到可添加的城市")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(searchResults) { city in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(city.name)
                                    Text(city.region + " · " + city.identifier)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("添加") {
                                    core.addCity(city)
                                    query = ""
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Label("添加城市", systemImage: "plus.circle")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("世界时钟")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Button("恢复默认城市") { core.resetDefaults() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            core.onlyFavorites.toggle()
                        } label: {
                            Image(systemName: core.onlyFavorites ? "star.fill" : "star")
                        }
                        EditButton()
                    }
                }
            }
            .onReceive(timer) { _ in
                core.refresh()
            }
            .onAppear {
                core.refresh()
            }
        }
    }
}

// MARK: - 城市卡片
struct CityCardView: View {
    let city: WorldCity
    let date: Date
    @ObservedObject var core: WorldClockCore

    private var isDay: Bool {
        core.isDaytime(date, timeZone: city.timeZone)
    }

    private var dayGradient: LinearGradient {
        LinearGradient(colors: [Color.orange, Color(red: 0.96, green: 0.62, blue: 0.28)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var nightGradient: LinearGradient {
        LinearGradient(colors: [Color.indigo, Color(red: 0.08, green: 0.09, blue: 0.20)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 16)
                .fill(isDay ? dayGradient : nightGradient)
                .shadow(color: Color.black.opacity(0.12), radius: 6, y: 3)

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: isDay ? "sun.max.fill" : "moon.stars.fill")
                            .font(.subheadline)
                        Text(city.name)
                            .font(.headline)
                        if city.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption)
                        }
                    }
                    Text(city.region + " · " + city.identifier)
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(Color.white.opacity(0.75))
                    Text(core.dateString(date, timeZone: city.timeZone))
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.9))
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 8) {
                    Text(core.timeString(date, timeZone: city.timeZone))
                        .font(.system(size: 28, weight: .semibold, design: .monospaced))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(core.offsetText(date, timeZone: city.timeZone))
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.20), in: Capsule())
                }
            }
            .padding(14)
            .foregroundStyle(Color.white)
        }
        .frame(height: 104)
        .animation(.spring(response: 0.35), value: isDay)
        .contextMenu {
            Button(city.isFavorite ? "取消收藏" : "收藏城市") {
                core.toggleFavorite(city)
            }
            Button("删除城市", role: .destructive) {
                core.removeCity(city)
            }
        }
    }
}

// MARK: - 时区换算面板
struct ConverterPanel: View {
    @ObservedObject var core: WorldClockCore
    @State private var inputTime = Date()
    @State private var sourceID = "Asia/Shanghai"
    @State private var targetID = "America/New_York"

    private var convertedDate: Date? {
        core.convert(inputTime, from: sourceID, to: targetID)
    }

    private var targetZone: TimeZone? {
        TimeZone(identifier: targetID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker("时间点", selection: $inputTime, displayedComponents: [.hourAndMinute])

            Picker("源时区", selection: $sourceID) {
                ForEach(WorldClockCore.catalog, id: \.identifier) { city in
                    Text(city.name + "（" + city.region + "）")
                        .tag(city.identifier)
                }
            }

            Picker("目标时区", selection: $targetID) {
                ForEach(WorldClockCore.catalog, id: \.identifier) { city in
                    Text(city.name + "（" + city.region + "）")
                        .tag(city.identifier)
                }
            }

            if let result = convertedDate, let zone = targetZone {
                VStack(alignment: .leading, spacing: 8) {
                    Text("换算结果")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(alignment: .center) {
                        Text(core.shortTimeString(result, timeZone: zone))
                            .font(.system(size: 34, weight: .bold, design: .monospaced))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(core.dateString(result, timeZone: zone))
                                .font(.caption)
                            Text(core.offsetText(result, timeZone: zone))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 5) {
                        Image(systemName: core.isDaytime(result, timeZone: zone)
                              ? "sun.max.fill" : "moon.stars.fill")
                        Text(core.isDaytime(result, timeZone: zone) ? "白天" : "夜间")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: [Color.blue.opacity(0.12), Color.purple.opacity(0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 12)
                )
                .animation(.spring(response: 0.3), value: result)
            } else {
                Text("请选择有效的时区")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
