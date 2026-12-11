import Foundation

// MARK: - 枚举定义
enum RecipeBoxCategory: String, Codable, CaseIterable, Identifiable {
    case breakfast = "早餐"
    case lunch = "午餐"
    case dinner = "晚餐"
    case dessert = "甜点"
    case drink = "饮品"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .breakfast: return "sunrise.fill"
        case .lunch: return "sun.max.fill"
        case .dinner: return "moon.stars.fill"
        case .dessert: return "birthday.cake.fill"
        case .drink: return "cup.and.saucer.fill"
        }
    }
}
enum RecipeBoxDifficulty: String, Codable, CaseIterable, Identifiable {
    case easy = "简单"
    case medium = "中等"
    case hard = "困难"
    var id: String { rawValue }
}
enum RecipeBoxIngredientGroup: String, Codable, CaseIterable, Identifiable {
    case vegetable = "蔬菜"
    case meat = "肉蛋"
    case staple = "主食"
    case dairy = "乳品"
    case fruit = "水果"
    case seasoning = "调料"
    case other = "其他"
    var id: String { rawValue }
}
// MARK: - 数据模型

struct RecipeBoxIngredient: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var quantity: String
    var unit: String
    var group: RecipeBoxIngredientGroup
}

struct RecipeBoxStep: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var text: String
    var timerMinutes: Int? = nil
}

struct RecipeBoxRecipe: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var category: RecipeBoxCategory
    var difficulty: RecipeBoxDifficulty
    var durationMinutes: Int
    var servings: Int
    var tags: [String]
    var ingredients: [RecipeBoxIngredient]
    var steps: [RecipeBoxStep]
    var notes: String
    var cover: String
    var usesSymbol: Bool
    var isFavorite: Bool
    var cookedCount: Int
    var lastCookedDate: Date?

    init(
        id: UUID = UUID(),
        name: String,
        category: RecipeBoxCategory = .dinner,
        difficulty: RecipeBoxDifficulty = .easy,
        durationMinutes: Int = 30,
        servings: Int = 2,
        tags: [String] = [],
        ingredients: [RecipeBoxIngredient] = [],
        steps: [RecipeBoxStep] = [],
        notes: String = "",
        cover: String = "🍽️",
        usesSymbol: Bool = false,
        isFavorite: Bool = false,
        cookedCount: Int = 0,
        lastCookedDate: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.difficulty = difficulty
        self.durationMinutes = durationMinutes
        self.servings = servings
        self.tags = tags
        self.ingredients = ingredients
        self.steps = steps
        self.notes = notes
        self.cover = cover
        self.usesSymbol = usesSymbol
        self.isFavorite = isFavorite
        self.cookedCount = cookedCount
        self.lastCookedDate = lastCookedDate
    }
}

struct RecipeBoxShoppingItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var quantity: String
    var unit: String
    var group: RecipeBoxIngredientGroup
    var isChecked: Bool = false
}

struct RecipeBoxStorage: Codable {
    var recipes: [RecipeBoxRecipe] = []
    var shoppingItems: [RecipeBoxShoppingItem] = []
}

// MARK: - 持久化 Store

@MainActor
final class RecipeBoxStore: ObservableObject {
    @Published var recipes: [RecipeBoxRecipe] = []
    @Published var shoppingItems: [RecipeBoxShoppingItem] = []

    private var dataURL: URL {
        let dirs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        return dirs[dirs.count - 1].appendingPathComponent("recipebox_data.json")
    }

    init() {
        loadFromDisk()
    }

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: dataURL.path),
              let data = try? Data(contentsOf: dataURL),
              let decoded = try? JSONDecoder().decode(RecipeBoxStorage.self, from: data) else {
            recipes = RecipeBoxStore.sampleRecipes
            shoppingItems = []
            return
        }
        recipes = decoded.recipes
        shoppingItems = decoded.shoppingItems
    }

    func save() {
        let storage = RecipeBoxStorage(recipes: recipes, shoppingItems: shoppingItems)
        guard let data = try? JSONEncoder().encode(storage) else { return }
        try? data.write(to: dataURL, options: .atomic)
    }

    // MARK: 菜谱 CRUD

    func addRecipe(_ recipe: RecipeBoxRecipe) {
        recipes.insert(recipe, at: 0)
        save()
    }

    func updateRecipe(_ recipe: RecipeBoxRecipe) {
        guard let index = recipes.firstIndex(where: { $0.id == recipe.id }) else { return }
        recipes[index] = recipe
        save()
    }

    func deleteRecipe(id: UUID) {
        recipes.removeAll { $0.id == id }
        save()
    }

    func toggleFavorite(id: UUID) {
        guard let index = recipes.firstIndex(where: { $0.id == id }) else { return }
        recipes[index].isFavorite.toggle()
        save()
    }

    func recordCooked(id: UUID) {
        guard let index = recipes.firstIndex(where: { $0.id == id }) else { return }
        recipes[index].cookedCount += 1
        recipes[index].lastCookedDate = Date()
        save()
    }

    // MARK: 购物清单

    func generateShoppingList(from selectedRecipes: [RecipeBoxRecipe]) {
        var merged: [String: RecipeBoxShoppingItem] = [:]
        for recipe in selectedRecipes {
            for ingredient in recipe.ingredients {
                let key = ingredient.name.trimmingCharacters(in: .whitespaces).lowercased() + "|" + ingredient.unit
                if let existing = merged[key] {
                    merged[key]?.quantity = RecipeBoxStore.combine(existing.quantity, ingredient.quantity)
                } else {
                    merged[key] = RecipeBoxShoppingItem(
                        name: ingredient.name,
                        quantity: ingredient.quantity,
                        unit: ingredient.unit,
                        group: ingredient.group
                    )
                }
            }
        }
        shoppingItems = merged.values.sorted { left, right in
            let li = RecipeBoxIngredientGroup.allCases.firstIndex(of: left.group) ?? 0
            let ri = RecipeBoxIngredientGroup.allCases.firstIndex(of: right.group) ?? 0
            if li != ri { return li < ri }
            return left.name < right.name
        }
        save()
    }

    func addIngredientsToShopping(from recipe: RecipeBoxRecipe) {
        var updated = shoppingItems
        for ingredient in recipe.ingredients {
            let key = ingredient.name.lowercased() + "|" + ingredient.unit
            if let index = updated.firstIndex(where: { $0.name.lowercased() + "|" + $0.unit == key }) {
                updated[index].quantity = RecipeBoxStore.combine(updated[index].quantity, ingredient.quantity)
            } else {
                updated.append(RecipeBoxShoppingItem(
                    name: ingredient.name,
                    quantity: ingredient.quantity,
                    unit: ingredient.unit,
                    group: ingredient.group
                ))
            }
        }
        shoppingItems = updated
        save()
    }

    func toggleShoppingItem(id: UUID) {
        guard let index = shoppingItems.firstIndex(where: { $0.id == id }) else { return }
        shoppingItems[index].isChecked.toggle()
        save()
    }

    func removeShoppingItem(id: UUID) {
        shoppingItems.removeAll { $0.id == id }
        save()
    }

    func clearShoppingList() {
        shoppingItems.removeAll()
        save()
    }

    private static func combine(_ a: String, _ b: String) -> String {
        if let x = Double(a), let y = Double(b) {
            let sum = x + y
            return sum.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(sum)) : String(sum)
        }
        return a.isEmpty ? b : (b.isEmpty ? a : "\(a) + \(b)")
    }

    // MARK: 统计

    var totalRecipes: Int { recipes.count }

    var totalCooked: Int {
        recipes.reduce(0) { $0 + $1.cookedCount }
    }

    var mostCooked: [RecipeBoxRecipe] {
        recipes.filter { $0.cookedCount > 0 }.sorted { $0.cookedCount > $1.cookedCount }
    }

    var recentlyCooked: [RecipeBoxRecipe] {
        recipes.filter { $0.lastCookedDate != nil }.sorted {
            ($0.lastCookedDate ?? .distantPast) > ($1.lastCookedDate ?? .distantPast)
        }
    }

    // MARK: JSON 导入导出（throws，不用 Result）

    func exportJSON() throws -> Data {
        let storage = RecipeBoxStorage(recipes: recipes, shoppingItems: shoppingItems)
        return try JSONEncoder().encode(storage)
    }

    func importJSON(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(RecipeBoxStorage.self, from: data)
        recipes = decoded.recipes
        shoppingItems = decoded.shoppingItems
        save()
    }

    // MARK: 内置示例菜谱

    private static func ing(_ name: String, _ quantity: String, _ unit: String, _ group: RecipeBoxIngredientGroup) -> RecipeBoxIngredient {
        RecipeBoxIngredient(name: name, quantity: quantity, unit: unit, group: group)
    }

    private static func stp(_ text: String, _ timer: Int? = nil) -> RecipeBoxStep {
        RecipeBoxStep(text: text, timerMinutes: timer)
    }

    static let sampleRecipes: [RecipeBoxRecipe] = [
        RecipeBoxRecipe(name: "番茄炒蛋", category: .lunch, difficulty: .easy, durationMinutes: 15, servings: 2,
            tags: ["家常", "快手"],
            ingredients: [ing("番茄", "2", "个", .vegetable), ing("鸡蛋", "3", "个", .meat), ing("盐", "适量", "", .seasoning)],
            steps: [stp("番茄切块，鸡蛋打散加盐。"), stp("热油炒蛋至凝固盛出。", 3), stp("炒番茄出汁后倒回鸡蛋翻匀。", 4)],
            notes: "番茄去皮口感更好。", cover: "🍅", isFavorite: true),
        RecipeBoxRecipe(name: "皮蛋瘦肉粥", category: .breakfast, difficulty: .easy, durationMinutes: 35, servings: 3,
            tags: ["早餐", "养胃"],
            ingredients: [ing("大米", "1", "杯", .staple), ing("皮蛋", "2", "个", .meat), ing("瘦肉", "100", "克", .meat), ing("姜", "少许", "", .vegetable)],
            steps: [stp("大米淘洗后加水煮开。", 10), stp("转小火熬至粘稠。", 20), stp("加入皮蛋和瘦肉丝煮熟。", 5)],
            notes: "米粒提前泡半小时更省时。", cover: "🥣"),
        RecipeBoxRecipe(name: "蒜香西兰花", category: .dinner, difficulty: .easy, durationMinutes: 12, servings: 2,
            tags: ["素菜", "快手"],
            ingredients: [ing("西兰花", "1", "颗", .vegetable), ing("蒜", "3", "瓣", .vegetable), ing("橄榄油", "1", "勺", .seasoning)],
            steps: [stp("西兰花掰小朵焯水。", 3), stp("爆香蒜末。", 1), stp("下西兰花快炒调味。", 3)],
            notes: "焯水后过凉水保持翠绿。", cover: "🥦"),
        RecipeBoxRecipe(name: "红烧排骨", category: .dinner, difficulty: .medium, durationMinutes: 60, servings: 4,
            tags: ["家常", "硬菜"],
            ingredients: [ing("排骨", "500", "克", .meat), ing("冰糖", "20", "克", .seasoning), ing("生抽", "2", "勺", .seasoning), ing("八角", "1", "个", .seasoning)],
            steps: [stp("排骨冷水下锅焯水。", 8), stp("炒糖色至枣红。", 3), stp("下排骨翻炒上色。", 5), stp("加水没过排骨炖煮。", 40)],
            notes: "收汁时勤翻动防止糊锅。", cover: "🍖", isFavorite: true),
        RecipeBoxRecipe(name: "柠檬蜂蜜水", category: .drink, difficulty: .easy, durationMinutes: 5, servings: 1,
            tags: ["饮品", "清爽"],
            ingredients: [ing("柠檬", "1", "片", .fruit), ing("蜂蜜", "1", "勺", .seasoning), ing("温水", "300", "毫升", .other)],
            steps: [stp("柠檬切片去籽。"), stp("温水化开蜂蜜。"), stp("放入柠檬片浸泡。", 2)],
            notes: "水温不要超过 60 度。", cover: "🍋"),
        RecipeBoxRecipe(name: "提拉米苏", category: .dessert, difficulty: .hard, durationMinutes: 90, servings: 6,
            tags: ["甜点", "免烤"],
            ingredients: [ing("马斯卡彭", "250", "克", .dairy), ing("手指饼干", "100", "克", .staple), ing("可可粉", "10", "克", .seasoning), ing("咖啡", "1", "杯", .other)],
            steps: [stp("马斯卡彭与蛋黄糊拌匀。", 10), stp("手指饼干蘸咖啡铺底。", 8), stp("层层叠放奶油糊。", 15), stp("冷藏定型。", 60)],
            notes: "冷藏至少四小时风味更佳。", cover: "🍰"),
        RecipeBoxRecipe(name: "蛋炒饭", category: .lunch, difficulty: .easy, durationMinutes: 15, servings: 2,
            tags: ["快手", "主食"],
            ingredients: [ing("隔夜米饭", "2", "碗", .staple), ing("鸡蛋", "2", "个", .meat), ing("葱花", "适量", "", .vegetable)],
            steps: [stp("鸡蛋炒散盛出。", 2), stp("下米饭炒至粒粒分明。", 5), stp("倒入鸡蛋和葱花翻匀。", 2)],
            notes: "隔夜饭水分少更适合炒制。", cover: "🍚"),
        RecipeBoxRecipe(name: "香煎三文鱼", category: .dinner, difficulty: .medium, durationMinutes: 25, servings: 2,
            tags: ["西餐", "高蛋白"],
            ingredients: [ing("三文鱼", "2", "块", .meat), ing("黑胡椒", "适量", "", .seasoning), ing("柠檬", "半个", "", .fruit)],
            steps: [stp("三文鱼擦干水分撒盐和胡椒。", 5), stp("皮朝下小火煎。", 6), stp("翻面煎熟挤柠檬汁。", 4)],
            notes: "煎制时不要频繁翻动。", cover: "🐟"),
        RecipeBoxRecipe(name: "牛油果奶昔", category: .drink, difficulty: .easy, durationMinutes: 8, servings: 2,
            tags: ["饮品", "健康"],
            ingredients: [ing("牛油果", "1", "个", .fruit), ing("牛奶", "250", "毫升", .dairy), ing("冰块", "适量", "", .other)],
            steps: [stp("牛油果去核取肉。"), stp("所有材料放入搅拌机。", 2), stp("打至顺滑即可。", 3)],
            notes: "加少许蜂蜜更好喝。", cover: "🥑"),
        RecipeBoxRecipe(name: "南瓜小米粥", category: .breakfast, difficulty: .easy, durationMinutes: 30, servings: 3,
            tags: ["早餐", "养胃"],
            ingredients: [ing("南瓜", "200", "克", .vegetable), ing("小米", "半", "杯", .staple), ing("枸杞", "少许", "", .other)],
            steps: [stp("南瓜去皮切块。"), stp("小米与南瓜同煮。", 20), stp("出锅前撒枸杞。", 3)],
            notes: "小米淘洗一遍即可，勿反复搓洗。", cover: "🎃")
    ]
}
