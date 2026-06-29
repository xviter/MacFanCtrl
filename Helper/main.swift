import Foundation
import os.log

/// Helper 进程入口。
///
/// - 以 root 身份由 launchd 启动（通过主 App 的 SMAppService 安装）
/// - 监听 Mach 服务 `com.zhujun.macfanctrl.helper`
/// - 主 App 通过 NSXPCConnection 与之通信
/// - 当前不主动退出；由 launchd 控制生命周期
let log = OSLog(subsystem: HelperConstants.bundleIdentifier, category: "main")

os_log("MacFanCtrlHelper starting. pid=%{public}d uid=%{public}d",
       log: log, type: .info, getpid(), getuid())

final class ServiceDelegate: NSObject, NSXPCListenerDelegate {
    let service = HelperService()

    func listener(_ listener: NSXPCListener,
                  shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        os_log("Accepting new XPC connection from pid=%{public}d",
               log: log, type: .info, newConnection.processIdentifier)

        newConnection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        newConnection.exportedObject = service
        newConnection.invalidationHandler = {
            os_log("Connection invalidated", log: log, type: .info)
        }
        newConnection.interruptionHandler = {
            os_log("Connection interrupted", log: log, type: .info)
        }
        newConnection.resume()
        return true
    }
}

let delegate = ServiceDelegate()
let listener = NSXPCListener(machServiceName: HelperConstants.machServiceName)
listener.delegate = delegate
listener.resume()

os_log("Listener resumed on %{public}@", log: log, type: .info, HelperConstants.machServiceName)

// 阻塞主线程，等待 XPC 请求
dispatchMain()
