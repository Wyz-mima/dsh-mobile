import Foundation
import CoreGraphics
import SwiftUI

// 粒子模型（值类型，不递归持有自身；使用成员构造器，参数顺序 = 声明顺序）
struct ParticleFieldLabParticle {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var tint: Int
    var seed: Double
}

// 颜色：不使用 init(hex:)，避免与工程全局符号冲突
struct ParticleFieldLabRGB {
    var r: Double
    var g: Double
    var b: Double
}

struct ParticleFieldLabPresetConfig {
    var speed: Double
    var gravity: Double
    var trail: Double
    var particleSize: Double
    var pointerForce: Double
    var palette: [ParticleFieldLabRGB]
}

enum ParticleFieldLabPreset: String, CaseIterable, Identifiable, Codable {
    case starDust
    case firefly
    case vortex

    var id: String { rawValue }

    var label: String {
        switch self {
        case .starDust: return "星尘"
        case .firefly: return "萤火"
        case .vortex: return "漩涡"
        }
    }

    var config: ParticleFieldLabPresetConfig {
        switch self {
        case .starDust:
            return ParticleFieldLabPresetConfig(
                speed: 1.0, gravity: 0.35, trail: 0.55, particleSize: 2.4, pointerForce: 0.8,
                palette: [ParticleFieldLabRGB(r: 0.55, g: 0.85, b: 1.0), ParticleFieldLabRGB(r: 0.85, g: 0.92, b: 1.0), ParticleFieldLabRGB(r: 0.45, g: 0.65, b: 1.0)]
            )
        case .firefly:
            return ParticleFieldLabPresetConfig(
                speed: 0.8, gravity: 0.9, trail: 0.35, particleSize: 3.0, pointerForce: 0.6,
                palette: [ParticleFieldLabRGB(r: 0.75, g: 1.0, b: 0.45), ParticleFieldLabRGB(r: 1.0, g: 0.9, b: 0.35), ParticleFieldLabRGB(r: 0.45, g: 0.95, b: 0.6)]
            )
        case .vortex:
            return ParticleFieldLabPresetConfig(
                speed: 1.4, gravity: 0.2, trail: 0.9, particleSize: 2.0, pointerForce: 1.2,
                palette: [ParticleFieldLabRGB(r: 0.75, g: 0.5, b: 1.0), ParticleFieldLabRGB(r: 0.45, g: 0.7, b: 1.0), ParticleFieldLabRGB(r: 0.95, g: 0.55, b: 0.9)]
            )
        }
    }
}

struct ParticleFieldLabSettings: Codable {
    var particleCount: Int
    var speed: Double
    var gravity: Double
    var trail: Double
    var particleSize: Double
    var pointerForce: Double
    var presetRaw: String
}

struct ParticleFieldLabSnapshot: Codable, Identifiable {
    var id: UUID
    var name: String
    var presetRaw: String
    var particleCount: Int
    var speed: Double
    var gravity: Double
    var trail: Double
    var particleSize: Double
    var pointerForce: Double
}

final class ParticleFieldLabCore: ObservableObject {
    @Published var particles: [ParticleFieldLabParticle] = []
    @Published var particleCount: Int = 120
    @Published var speed: Double = 1.0
    @Published var gravity: Double = 0.35
    @Published var trail: Double = 0.55
    @Published var particleSize: Double = 2.4
    @Published var pointerForce: Double = 0.8
    @Published var isAttracting: Bool = true
    @Published var activePreset: ParticleFieldLabPreset = .starDust
    @Published var isRunning: Bool = true
    @Published var snapshots: [ParticleFieldLabSnapshot] = []

    // 非发布状态：由视图写入，避免每帧额外触发 objectWillChange
    var canvasSize: CGSize = CGSize(width: 400, height: 400)
    var pointer: CGPoint = .zero
    var pointerActive: Bool = false

    private var timer: Timer?
    private let defaults = UserDefaults.standard
    private let settingsKey = "ParticleFieldLab.settings.v1"
    private let snapshotsKey = "ParticleFieldLab.snapshots.v1"

    init() {
        loadSettings()
        loadSnapshots()
        rebuildParticles()
        start()
    }

    deinit {
        timer?.invalidate()
        timer = nil
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.step()
        }
        t.tolerance = 0.002
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func setBounds(_ size: CGSize) {
        canvasSize = size
    }

    func rebuildParticles() {
        let count = max(1, min(300, particleCount))
        let w = max(1, canvasSize.width)
        let h = max(1, canvasSize.height)
        let maxR = Double(min(w, h)) * 0.35
        var arr: [ParticleFieldLabParticle] = []
        arr.reserveCapacity(count)
        for i in 0..<count {
            let angle = Double(i) * (2.0 * Double.pi / Double(count))
            let radius = Double.random(in: 0...maxR)
            let x = w / 2.0 + CGFloat(cos(angle)) * CGFloat(radius)
            let y = h / 2.0 + CGFloat(sin(angle)) * CGFloat(radius)
            let vx = CGFloat.random(in: -30...30)
            let vy = CGFloat.random(in: -30...30)
            let p = ParticleFieldLabParticle(
                x: x, y: y, vx: vx, vy: vy,
                tint: i % 3, seed: Double.random(in: 0...1000)
            )
            arr.append(p)
        }
        particles = arr
    }

    private func step() {
        guard isRunning, !particles.isEmpty else { return }
        let dt = CGFloat(1.0 / 60.0)
        let w = max(1, canvasSize.width)
        let h = max(1, canvasSize.height)
        let cx = w / 2.0
        let cy = h / 2.0
        let now = CGFloat(Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
        let preset = activePreset
        var next = particles
        for i in next.indices {
            var p = next[i]
            var ax: CGFloat = 0
            var ay: CGFloat = 0
            switch preset {
            case .starDust:
                let dx = cx - p.x
                let dy = cy - p.y
                let d = max(hypot(dx, dy), 12)
                let f = CGFloat(gravity) * 26.0
                ax += f * dx / d
                ay += f * dy / d
            case .firefly:
                ay += CGFloat(gravity) * 18.0
                ax += CGFloat(sin(now * 1.7 + p.seed)) * 12.0
                ay += CGFloat(cos(now * 1.3 + p.seed)) * 8.0
            case .vortex:
                let dx = p.x - cx
                let dy = p.y - cy
                let d = max(hypot(dx, dy), 12)
                let f = CGFloat(gravity) * 95.0
                ax += -f * dy / d - f * dx / d * 0.35
                ay += f * dx / d - f * dy / d * 0.35
            }
            if pointerActive {
                let dx = pointer.x - p.x
                let dy = pointer.y - p.y
                let d2 = max(dx * dx + dy * dy, 120)
                let d = sqrt(d2)
                let f = (isAttracting ? 1.0 : -1.0) * CGFloat(pointerForce) * 4200.0 / d2
                ax += f * dx / d
                ay += f * dy / d
            }
            p.vx = (p.vx + ax * dt) * 0.985
            p.vy = (p.vy + ay * dt) * 0.985
            let sp = hypot(p.vx, p.vy)
            let limit = 220.0 * CGFloat(max(0.1, speed))
            if sp > limit {
                p.vx = p.vx / sp * limit
                p.vy = p.vy / sp * limit
            }
            p.x += p.vx * dt * CGFloat(speed)
            p.y += p.vy * dt * CGFloat(speed)
            let pad: CGFloat = 4
            if p.x < pad { p.x = pad; p.vx = abs(p.vx) * 0.9 }
            if p.x > w - pad { p.x = w - pad; p.vx = -abs(p.vx) * 0.9 }
            if p.y < pad { p.y = pad; p.vy = abs(p.vy) * 0.9 }
            if p.y > h - pad { p.y = h - pad; p.vy = -abs(p.vy) * 0.9 }
            next[i] = p
        }
        particles = next
    }

    func applyPreset(_ preset: ParticleFieldLabPreset) {
        activePreset = preset
        let c = preset.config
        speed = c.speed
        gravity = c.gravity
        trail = c.trail
        particleSize = c.particleSize
        pointerForce = c.pointerForce
        rebuildParticles()
        saveSettings()
    }

    func updateCount(_ newValue: Int) {
        particleCount = max(1, min(300, newValue))
        rebuildParticles()
        saveSettings()
    }

    func resetAll() {
        particleCount = 120
        isAttracting = true
        isRunning = true
        applyPreset(.starDust)
    }

    func saveSettings() {
        let s = ParticleFieldLabSettings(
            particleCount: particleCount, speed: speed, gravity: gravity,
            trail: trail, particleSize: particleSize, pointerForce: pointerForce,
            presetRaw: activePreset.rawValue
        )
        if let data = try? JSONEncoder().encode(s) {
            defaults.set(data, forKey: settingsKey)
        }
    }

    private func loadSettings() {
        guard let data = defaults.data(forKey: settingsKey),
              let s = try? JSONDecoder().decode(ParticleFieldLabSettings.self, from: data) else { return }
        particleCount = max(1, min(300, s.particleCount))
        speed = s.speed
        gravity = s.gravity
        trail = s.trail
        particleSize = s.particleSize
        pointerForce = s.pointerForce
        if let p = ParticleFieldLabPreset(rawValue: s.presetRaw) { activePreset = p }
    }

    func saveSnapshot() {
        let snap = ParticleFieldLabSnapshot(
            id: UUID(), name: "快照 \(snapshots.count + 1)",
            presetRaw: activePreset.rawValue, particleCount: particleCount,
            speed: speed, gravity: gravity, trail: trail,
            particleSize: particleSize, pointerForce: pointerForce
        )
        var arr = snapshots
        arr.append(snap)
        snapshots = arr
        persistSnapshots()
    }

    func restore(snapshot: ParticleFieldLabSnapshot) {
        particleCount = max(1, min(300, snapshot.particleCount))
        speed = snapshot.speed
        gravity = snapshot.gravity
        trail = snapshot.trail
        particleSize = snapshot.particleSize
        pointerForce = snapshot.pointerForce
        if let p = ParticleFieldLabPreset(rawValue: snapshot.presetRaw) { activePreset = p }
        rebuildParticles()
        saveSettings()
    }

    func removeSnapshot(id: UUID) {
        var arr = snapshots
        arr.removeAll { $0.id == id }
        snapshots = arr
        persistSnapshots()
    }

    private func persistSnapshots() {
        if let data = try? JSONEncoder().encode(snapshots) {
            defaults.set(data, forKey: snapshotsKey)
        }
    }

    private func loadSnapshots() {
        guard let data = defaults.data(forKey: snapshotsKey),
              let arr = try? JSONDecoder().decode([ParticleFieldLabSnapshot].self, from: data) else { return }
        snapshots = arr
    }
}
