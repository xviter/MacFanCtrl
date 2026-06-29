import Foundation
import os.log

/// 主 App 与 Helper 之间的 XPC 客户端。
///
/// 设计要点：
/// - 懒连接：首次调用 API 时创建 `NSXPCConnection`
/// - 自动重连：当 connection.invalidationHandler 触发后下一次调用会重建
/// - 所有发往 reply 的回调会切到 main，方便驱动 SwiftUI
/// - 公开方法应在主线程调用（与 SwiftUI 视图配套）
final class HelperConnection: ObservableObject {
    static let log = OSLog(subsystem: "com.zhujun.macfanctrl", category: "xpc")

    /// 最近一次 ping 的返回（用于 UI 显示）。
    @Published private(set) var lastPing: String?
    /// 是否当前与 Helper 建立了有效连接（即最近一次 ping 成功）。
    @Published private(set) var isAlive: Bool = false
    /// 最近一次 XPC 调用的错误。
    @Published private(set) var lastError: String?

    private var connection: NSXPCConnection?

    /// 主动建立连接并发一次 ping。
    func connect() {
        ensureConnection()
        ping()
    }

    /// 主动断开（一般无需手动调用，除非要重置）。
    func disconnect() {
        connection?.invalidate()
        connection = nil
        isAlive = false
    }

    /// 心跳：成功则更新 `lastPing` / `isAlive`。
    func ping() {
        proxy { [weak self] proxy in
            proxy?.ping { version, pid, uid in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.lastPing = "\(version) · pid=\(pid) · uid=\(uid)"
                    self.isAlive = true
                    self.lastError = nil
                }
            }
        }
    }

    /// 读取所有风扇快照；失败时调用 completion 时 readings 为空。
    func readFanReadings(_ completion: @escaping (_ readings: [FanReading]) -> Void) {
        proxy { dispatchFailed in
            guard let proxy = dispatchFailed else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            proxy.readFanReadings { dicts in
                let readings = dicts.compactMap { FanReading(dict: $0) }
                DispatchQueue.main.async {
                    completion(readings)
                }
            }
        }
    }

    /// 设置某风扇的目标 RPM。
    func setFanTarget(_ index: Int, rpm: Double,
                      completion: @escaping (Result<Void, Error>) -> Void) {
        proxy { proxy in
            guard let proxy else {
                DispatchQueue.main.async { completion(.failure(Self.notConnectedError)) }
                return
            }
            proxy.setFanTarget(index, rpm: rpm) { ok, err in
                DispatchQueue.main.async {
                    completion(ok ? .success(()) : .failure(Self.makeError(err)))
                }
            }
        }
    }

    /// 切换某风扇是否为强制模式。
    func setFanForced(_ index: Int, forced: Bool,
                      completion: @escaping (Result<Void, Error>) -> Void) {
        proxy { proxy in
            guard let proxy else {
                DispatchQueue.main.async { completion(.failure(Self.notConnectedError)) }
                return
            }
            proxy.setFanForced(index, forced: forced) { ok, err in
                DispatchQueue.main.async {
                    completion(ok ? .success(()) : .failure(Self.makeError(err)))
                }
            }
        }
    }

    /// 把所有风扇恢复为 Auto。
    func restoreAllAuto(completion: @escaping (Result<Void, Error>) -> Void) {
        proxy { proxy in
            guard let proxy else {
                DispatchQueue.main.async { completion(.failure(Self.notConnectedError)) }
                return
            }
            proxy.restoreAllAuto { ok, err in
                DispatchQueue.main.async {
                    completion(ok ? .success(()) : .failure(Self.makeError(err)))
                }
            }
        }
    }

    /// 退出场景：同步等待 restoreAllAuto 完成（最多等 `timeout` 秒）。
    /// 必须在主线程外调用（applicationWillTerminate 已经是主线程，这里要 dispatch 到别处）。
    @discardableResult
    func restoreAllAutoSync(timeout: TimeInterval = 2.0) -> Bool {
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        DispatchQueue.global().async {
            // proxy 的 ensureConnection 必须在主线程访问 NSXPCConnection 也无所谓——
            // NSXPCConnection 本身是线程安全的；这里我们直接在背景线程发 proxy 调用。
            guard let p = self.connection?.remoteObjectProxyWithErrorHandler({ _ in sem.signal() })
                    as? HelperProtocol else {
                sem.signal()
                return
            }
            p.restoreAllAuto { success, _ in
                ok = success
                sem.signal()
            }
        }
        _ = sem.wait(timeout: .now() + timeout)
        return ok
    }

    // MARK: - 内部

    /// 拿到强类型 remoteObjectProxy；连接失效时会重建。
    /// `block` 在主线程上被调用一次。
    private func proxy(_ block: @escaping (HelperProtocol?) -> Void) {
        ensureConnection()
        let proxy = connection?.remoteObjectProxyWithErrorHandler { [weak self] error in
            DispatchQueue.main.async {
                self?.isAlive = false
                self?.lastError = error.localizedDescription
                os_log("XPC error: %{public}@",
                       log: Self.log, type: .error, error.localizedDescription)
            }
        } as? HelperProtocol
        block(proxy)
    }

    /// 如果尚未建立或已失效，重新建立连接。
    private func ensureConnection() {
        if let conn = connection, conn.isValid { return }
        let conn = NSXPCConnection(machServiceName: HelperConstants.machServiceName,
                                   options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        conn.invalidationHandler = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isAlive = false
                self.connection = nil
                os_log("XPC connection invalidated", log: Self.log, type: .info)
            }
        }
        conn.interruptionHandler = { [weak self] in
            DispatchQueue.main.async {
                self?.isAlive = false
                os_log("XPC connection interrupted", log: Self.log, type: .info)
            }
        }
        conn.resume()
        self.connection = conn
    }
}

// MARK: - NSXPCConnection isValid 兼容

private extension NSXPCConnection {
    /// SDK 没暴露 isValid；用一个最小代理判断"还可用"。
    /// 我们通过捕获 invalidationHandler 来同步状态，这里始终返回 true，
    /// 真正失效时 invalidationHandler 会把 self.connection 清掉。
    var isValid: Bool { true }
}

// MARK: - Error helpers

extension HelperConnection {
    fileprivate static var notConnectedError: NSError {
        NSError(domain: "MacFanCtrl.Helper", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Helper 未连接"])
    }

    fileprivate static func makeError(_ message: String?) -> NSError {
        NSError(domain: "MacFanCtrl.Helper", code: -2,
                userInfo: [NSLocalizedDescriptionKey: message ?? "Helper 调用失败"])
    }
}
