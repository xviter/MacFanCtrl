import SwiftUI

/// 主窗口顶部的预设栏：
///   [📚 预设 ▼ "全部自动"]   [💾 另存为...]   [✏️ 重命名]   [🗑 删除]      [☑ 登录时启动]
struct PresetBar: View {
    @EnvironmentObject private var services: AppServices
    @ObservedObject var store: PresetStore
    @ObservedObject var launchAtLogin: LaunchAtLogin

    @State private var renamingPreset: Preset?
    @State private var newPresetName: String = ""
    @State private var showSaveSheet: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.stack")
                .foregroundStyle(.tint)

            Menu {
                ForEach(store.presets) { preset in
                    Button {
                        services.applyPreset(preset)
                    } label: {
                        HStack {
                            Text(preset.name)
                            if preset.id == store.activePresetID {
                                Spacer()
                                Image(systemName: "checkmark")
                            }
                            if preset.isBuiltIn {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(store.activePreset?.name ?? "(未选择)")
                        .font(.callout.weight(.medium))
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
            }
            .menuStyle(.borderlessButton)
            .frame(minWidth: 110, alignment: .leading)
            .help("切换预设")

            Divider().frame(height: 18)

            Button {
                newPresetName = suggestedNewPresetName()
                showSaveSheet = true
            } label: {
                Label("另存为", systemImage: "tray.and.arrow.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("把当前所有风扇模式保存为新预设")

            Button {
                if let preset = store.activePreset {
                    renamingPreset = preset
                    newPresetName = preset.name
                }
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.activePreset == nil)
            .help("重命名当前预设")

            Button {
                if let preset = store.activePreset {
                    store.remove(preset.id)
                }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(store.activePreset?.isBuiltIn ?? true)
            .help("删除当前预设（内置预设不可删除）")

            Spacer()

            Toggle(isOn: Binding(
                get: { launchAtLogin.isEnabled },
                set: { launchAtLogin.setEnabled($0) }
            )) {
                Label("登录时启动", systemImage: "power.circle")
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .help("勾选后用户登录时自动启动 MacFanCtrl")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 8))
        .sheet(isPresented: $showSaveSheet) {
            NameDialog(title: "另存为预设",
                       text: $newPresetName,
                       onConfirm: {
                           let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                           guard !trimmed.isEmpty else { return }
                           services.saveCurrentAsCustomPreset(name: trimmed)
                       })
        }
        .sheet(item: $renamingPreset) { preset in
            NameDialog(title: "重命名预设",
                       text: $newPresetName,
                       onConfirm: {
                           let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                           guard !trimmed.isEmpty else { return }
                           store.rename(preset.id, to: trimmed)
                       })
        }
    }

    private func suggestedNewPresetName() -> String {
        let base = "自定义预设"
        var n = 1
        var candidate = "\(base) \(n)"
        let names = Set(store.presets.map(\.name))
        while names.contains(candidate) {
            n += 1
            candidate = "\(base) \(n)"
        }
        return candidate
    }
}

/// 简易输入对话框（用作"重命名"/"另存为"）。
private struct NameDialog: View {
    let title: String
    @Binding var text: String
    var onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            TextField("名称", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("确定") {
                    onConfirm()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
    }
}
