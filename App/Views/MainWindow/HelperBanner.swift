import SwiftUI
import ServiceManagement

/// 顶部 Helper 安装/连接状态横幅。
/// 出现在主窗口 detail 区域最上方。
struct HelperBanner: View {
    @ObservedObject var installer: HelperInstaller
    @ObservedObject var connection: HelperConnection

    /// 用户点击「安装」时触发。
    var onInstall: () -> Void

    var body: some View {
        // 优先：如果 XPC 已活，就显示已连接（即使 SMAppService 不认为已注册，
        // 比如手动 launchctl bootstrap 加载的情况）
        if connection.isAlive {
            AnyView(connectedBanner)
        } else {
            AnyView(unconnectedBanner)
        }
    }

    @ViewBuilder
    private var unconnectedBanner: some View {
        switch installer.status {
        case .enabled:
            connectingBanner
        case .requiresApproval:
            approvalBanner
        case .notRegistered:
            notInstalledBanner
        case .notFound:
            notFoundBanner
        @unknown default:
            EmptyView()
        }
    }

    // MARK: - 各状态横幅

    private var notInstalledBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                .font(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 4) {
                Text("启用风扇控制需要安装系统助手")
                    .font(.headline)
                Text("Helper 以 root 身份运行，负责读取/写入 SMC 风扇键。安装时 macOS 会要求授权。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let err = installer.lastError {
                    Text(err)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .lineLimit(3)
                }
            }
            Spacer()
            Button(action: onInstall) {
                Text("安装")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private var approvalBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Helper 等待用户批准")
                    .font(.headline)
                Text("在「系统设置 → 通用 → 登录项与扩展 → 后台 →〈MacFanCtrl〉」中启用该助手。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("打开设置") {
                installer.openLoginItemsSettings()
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private var connectingBanner: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text("Helper 已启用，正在建立 XPC 连接…")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("重连") { connection.connect() }
                .buttonStyle(.bordered)
        }
        .padding(12)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private var connectedBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Helper 已连接")
                    .font(.callout.weight(.medium))
                if let p = connection.lastPing {
                    Text(p)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            Button("断开") { connection.disconnect() }
                .buttonStyle(.bordered)
        }
        .padding(12)
        .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private var notFoundBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text("找不到 Helper 的 launchd plist。请重新构建 App 后再试。")
                .font(.callout)
                .foregroundStyle(.red)
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}
