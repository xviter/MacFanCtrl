import Foundation
import os.log

/// 实现 `HelperProtocol` 的 XPC 服务对象。
///
/// 这个对象由 ServiceDelegate 持有，所有 reply block 必须最终被调用，
/// 否则 NSXPCConnection 会在远端被识别为"挂起"。
final class HelperService: NSObject, HelperProtocol {

    private let log = OSLog(subsystem: HelperConstants.bundleIdentifier, category: "service")

    // MARK: - Ping

    func ping(reply: @escaping (String, Int32, UInt32) -> Void) {
        os_log("ping", log: log, type: .debug)
        let version = "MacFanCtrlHelper v0.1.0 (protocol \(HelperConstants.protocolVersion))"
        reply(version, getpid(), getuid())
    }

    // MARK: - Read fans

    func readFanReadings(reply: @escaping ([NSDictionary]) -> Void) {
        os_log("readFanReadings", log: log, type: .debug)

        let smc = SMC.shared()
        let kr = smc.open()
        guard kr == 0, smc.isConnected else {
            os_log("SMC open failed kr=0x%{public}x", log: log, type: .error, kr)
            reply([])
            return
        }

        // 先尝试用 FNum 拿到风扇数；若被遮蔽则枚举最多 8 个槽位
        var fanCount = 0
        if let v = try? smc.readKey("FNum") {
            let n = Int(v.asDouble())
            if v.data.count > 0, n > 0, n < 16 { fanCount = n }
        }
        if fanCount == 0 {
            for i in 0..<8 {
                if (try? smc.keyInfo("F\(i)Ac")) != nil { fanCount = i + 1 } else { break }
            }
        }

        os_log("Detected %{public}d fan slot(s)", log: log, type: .info, fanCount)

        var results: [NSDictionary] = []
        for i in 0..<fanCount {
            let reading = FanReading(
                index: i,
                currentRPM: readDouble(smc, "F\(i)Ac"),
                minRPM:     readDouble(smc, "F\(i)Mn"),
                maxRPM:     readDouble(smc, "F\(i)Mx"),
                targetRPM:  readDouble(smc, "F\(i)Tg")
            )
            results.append(reading.toDictionary())
        }
        reply(results)
    }

    // MARK: - Write / Control

    func setFanTarget(_ fanIndex: Int,
                      rpm: Double,
                      reply: @escaping (Bool, String?) -> Void) {
        os_log("setFanTarget fan=%d rpm=%.0f", log: log, type: .info, fanIndex, rpm)
        guard isValidIndex(fanIndex) else {
            reply(false, "invalid fan index \(fanIndex)")
            return
        }
        let smc = SMC.shared()
        guard smc.open() == 0 else { reply(false, "SMC open failed"); return }
        let value = SMCValue.flt32(Float(rpm))
        do {
            try smc.writeKey("F\(fanIndex)Tg", value: value)
            reply(true, nil)
        } catch {
            reply(false, (error as NSError).localizedDescription)
        }
    }

    func setFanForced(_ fanIndex: Int,
                      forced: Bool,
                      reply: @escaping (Bool, String?) -> Void) {
        os_log("setFanForced fan=%d forced=%{public}@", log: log, type: .info,
               fanIndex, String(forced))
        guard isValidIndex(fanIndex) else {
            reply(false, "invalid fan index \(fanIndex)")
            return
        }
        let smc = SMC.shared()
        guard smc.open() == 0 else { reply(false, "SMC open failed"); return }

        // Apple Silicon 用小写的 F{i}md（与 Intel 时代的 F{i}Md 大小写不同！）
        // 写 1 = forced，0 = auto
        let mdKeys = ["F\(fanIndex)md", "F\(fanIndex)Md"]   // 优先小写，再回退大写（兼容 Intel）
        for mdKey in mdKeys {
            if (try? smc.keyInfo(mdKey)) != nil {
                do {
                    try smc.writeKey(mdKey, value: SMCValue.ui8(forced ? 1 : 0))
                    reply(true, nil)
                    return
                } catch {
                    os_log("%{public}@ write failed: %{public}@",
                           log: log, type: .info, mdKey,
                           (error as NSError).localizedDescription)
                }
            }
        }

        // 全都没找到再尝试 FS! 位掩码
        var mask: UInt16 = 0
        if let v = try? smc.readKey("FS!"), v.data.count >= 2 {
            let b = [UInt8](v.data)
            mask = (UInt16(b[0]) << 8) | UInt16(b[1])
        }
        let bit: UInt16 = 1 << UInt16(fanIndex)
        if forced { mask |= bit } else { mask &= ~bit }
        do {
            try smc.writeKey("FS!", value: SMCValue.ui16BE(mask))
            reply(true, nil)
        } catch {
            reply(false, (error as NSError).localizedDescription)
        }
    }

    func restoreAllAuto(reply: @escaping (Bool, String?) -> Void) {
        os_log("restoreAllAuto", log: log, type: .info)
        let smc = SMC.shared()
        guard smc.open() == 0 else { reply(false, "SMC open failed"); return }

        var errors: [String] = []
        if (try? smc.keyInfo("FS!")) != nil {
            do { try smc.writeKey("FS!", value: SMCValue.ui16BE(0)) }
            catch { errors.append("FS!: \((error as NSError).localizedDescription)") }
        }
        for i in 0..<8 {
            for mdKey in ["F\(i)md", "F\(i)Md"] {
                guard (try? smc.keyInfo(mdKey)) != nil else { continue }
                do { try smc.writeKey(mdKey, value: SMCValue.ui8(0)) }
                catch { errors.append("\(mdKey): \((error as NSError).localizedDescription)") }
                break
            }
        }
        if errors.isEmpty { reply(true, nil) }
        else { reply(false, errors.joined(separator: "; ")) }
    }

    // MARK: - Helpers

    private func isValidIndex(_ i: Int) -> Bool { i >= 0 && i < 8 }

    /// 读 SMC 键并解码为 Double；返回 nil 表示读取失败或值全零（视为不可用）。
    private func readDouble(_ smc: SMC, _ key: String) -> Double? {
        do {
            let v = try smc.readKey(key)
            if v.data.count == 0 { return nil }
            if v.data.allSatisfy({ $0 == 0 }) { return nil }
            let d = v.asDouble()
            return d.isNaN ? nil : d
        } catch {
            return nil
        }
    }
}
