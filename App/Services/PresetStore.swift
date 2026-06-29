import Foundation
import Combine

/// 预设管理：增 / 删 / 改 / 切换，UserDefaults JSON 持久化。
///
/// 内置 3 个预设（全部自动 / 静音 / 全速）始终存在、不可删除。
/// 用户可以在内置预设基础上"另存为"为自定义预设。
final class PresetStore: ObservableObject {
    @Published private(set) var presets: [Preset] = []
    @Published private(set) var activePresetID: UUID?

    private let presetsKey = "MacFanCtrl.Presets.v1"
    private let activeKey  = "MacFanCtrl.ActivePresetID.v1"

    init() {
        loadOrSeed()
    }

    // MARK: - CRUD

    /// 当前激活的预设。
    var activePreset: Preset? {
        guard let id = activePresetID else { return nil }
        return presets.first(where: { $0.id == id })
    }

    /// 把当前所有风扇模式保存为一个新的自定义预设。
    @discardableResult
    func saveCurrentAsCustom(name: String, modes: [Int: FanMode]) -> Preset {
        let entries = modes
            .sorted(by: { $0.key < $1.key })
            .map { PresetFanEntry(fanIndex: $0.key, mode: $0.value) }
        let preset = Preset(name: name, kind: .custom, fans: entries)
        presets.append(preset)
        activePresetID = preset.id
        persist()
        return preset
    }

    /// 重命名预设（内置可重命名但 kind 不变）。
    func rename(_ id: UUID, to newName: String) {
        guard let idx = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[idx].name = newName
        persist()
    }

    /// 删除自定义预设（内置预设忽略）。
    func remove(_ id: UUID) {
        guard let idx = presets.firstIndex(where: { $0.id == id }) else { return }
        guard !presets[idx].isBuiltIn else { return }
        let removingActive = (activePresetID == id)
        presets.remove(at: idx)
        if removingActive {
            activePresetID = presets.first?.id
        }
        persist()
    }

    /// 切换激活预设。
    func setActive(_ id: UUID) {
        guard presets.contains(where: { $0.id == id }) else { return }
        activePresetID = id
        persist()
    }

    /// 给定 fans 当前快照，返回这个预设应用后期望的 [fanIndex: FanMode]。
    /// 内置预设由 fan 的 min/max 实时生成。
    func resolveModes(for preset: Preset, against fans: [Fan]) -> [Int: FanMode] {
        switch preset.kind {
        case .allAuto:
            return Dictionary(uniqueKeysWithValues: fans.map { ($0.index, FanMode.auto) })
        case .silent:
            return Dictionary(uniqueKeysWithValues: fans.map { fan in
                let lo = fan.minRPM ?? 1500
                let hi = fan.maxRPM ?? 4000
                // 静音：min 与 max 之间偏下 20%
                let rpm = lo + (hi - lo) * 0.20
                return (fan.index, FanMode.fixed(rpm: round(rpm / 50) * 50))
            })
        case .full:
            return Dictionary(uniqueKeysWithValues: fans.map { fan in
                let hi = fan.maxRPM ?? 4500
                return (fan.index, FanMode.fixed(rpm: hi))
            })
        case .custom:
            return Dictionary(uniqueKeysWithValues:
                                preset.fans.map { ($0.fanIndex, $0.mode) })
        }
    }

    // MARK: - 持久化

    private func loadOrSeed() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: presetsKey),
           let decoded = try? JSONDecoder().decode([Preset].self, from: data) {
            presets = decoded
        }
        // 确保 3 个内置预设始终存在；按 kind 去重（每种内置只有一个）
        ensureBuiltIn(name: "全部自动", kind: .allAuto)
        ensureBuiltIn(name: "静音",     kind: .silent)
        ensureBuiltIn(name: "全速",     kind: .full)
        // 按内置在前、自定义在后排序
        presets.sort { lhs, rhs in
            if lhs.isBuiltIn != rhs.isBuiltIn { return lhs.isBuiltIn }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        // 激活预设
        if let s = defaults.string(forKey: activeKey),
           let uuid = UUID(uuidString: s),
           presets.contains(where: { $0.id == uuid }) {
            activePresetID = uuid
        } else {
            activePresetID = presets.first?.id
        }
        persist() // 把首次播种的 ID 写回
    }

    private func ensureBuiltIn(name: String, kind: PresetKind) {
        if !presets.contains(where: { $0.kind == kind }) {
            presets.append(Preset(name: name, kind: kind))
        }
    }

    private func persist() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(presets) {
            defaults.set(data, forKey: presetsKey)
        }
        if let id = activePresetID {
            defaults.set(id.uuidString, forKey: activeKey)
        } else {
            defaults.removeObject(forKey: activeKey)
        }
    }
}
