# MacFanCtrl

> Apple Silicon 专属的 Mac 风扇监控与控制工具，开源、轻量、原生 SwiftUI。

[![macOS](https://img.shields.io/badge/macOS-13%2B-blue)](https://www.apple.com/macos/)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%E2%80%93M5-success)](#system-requirements)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange)](https://swift.org)

## 项目介绍

MacFanCtrl 是一款面向 Apple Silicon Mac 的风扇控制工具，目标是用**最少的依赖**和**最克制的设计**完成 Macs Fan Control 的核心使用体验：实时看到机器各处温度、看到风扇当前转速、并能在需要散热或者想要安静时**自由切换风扇策略**。

它和别的工具相比有几个显著差异：

- **完全使用 SwiftUI 原生构建**，没有 Qt / Electron 这类外壳，单 App 包体压缩后不到 1 MB
- **读写解耦**：主 App 在用户态直接读传感器/风扇数值，只有当你真要"动手"调风扇时，才会走 root 特权助手。日常监控零特权介入
- **退出即恢复**：任何风扇被你切到「固定 RPM」或「曲线」后，关闭 App 时会自动回到系统 Auto，不会留下"忘了恢复"的卡死状态
- **完整保留风扇控制曲线编辑器**：在二维平面上拖动控制点，绑定任意温度传感器，实时预览当前温度落在哪段
- **预设管理**：内置「全部自动 / 静音 / 全速」三个预设 + 任意自定义。一键切换适配不同场景（写代码 / 玩游戏 / 渲染 / 出门）

整个项目对 macOS 13+ / Apple Silicon (M1 ~ M5) 做了完整支持，并在 M5 / macOS 26 真机上完成调试验证。

## 特性

- 🌡️ 实时显示所有 HID 温度传感器（SoC die、PMU、SSD、电池…）
- 🌀 自动识别风扇槽位，显示当前 / 最小 / 最大 / 目标 RPM
- 🎛️ 三种风扇模式：**自动** · **固定 RPM**（滑块） · **曲线联动**（拖拽控制点）
- 📈 曲线模式：任意温度传感器作为输入，每秒插值 + 低通滤波 + 下发阈值
- 💾 预设管理：3 个内置（全部自动 / 静音 / 全速） + 任意自定义
- 📊 菜单栏自定义视图：实时温度 + 平均 RPM，手动控制时图标变橙色
- 🔐 特权助手通过 XPC 严格隔离，主 App 用户态运行，写 SMC 才走 root
- 🚪 退出 App 时自动恢复所有风扇为 Auto，绝不留下"卡住"状态

## 截图

> _(待添加：主窗口 + 菜单栏 Popover + 曲线编辑器)_

## 系统要求 <a name="system-requirements"></a>

- **macOS 13 Ventura** 及以上
- **Apple Silicon**（M1 / M2 / M3 / M4 / M5 系列）
- 无风扇机型（如 MacBook Air）只能监控温度

## 快速开始

### 方式 A：下载二进制
1. 从 [Releases](../../releases) 下载最新的 `MacFanCtrl-*.dmg`
2. 双击挂载 → 拖 `MacFanCtrl.app` 到 `应用程序`
3. 双击 `install-helper.command` 安装特权助手（弹出密码框，输入登录密码即可）
4. 从 Launchpad 启动 MacFanCtrl，菜单栏会出现 🌀 图标

### 方式 B：从源码构建
```bash
git clone https://github.com/xviter/MacFanCtrl.git
cd MacFanCtrl
brew install xcodegen
xcodegen generate
xcodebuild -scheme MacFanCtrl -configuration Release build \
  CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO
```
构建产物在 `build/Build/Products/Release/MacFanCtrl.app`。

## 怎么用

打开 App 后菜单栏会出现 🌀 风扇图标，附带显示**最高传感器温度 + 平均风扇 RPM**。

- **左键点击图标** → 弹出迷你面板，显示关键温度卡 + 风扇列表 + 「全部恢复 Auto」按钮
- **从面板点「打开主窗口」** → 主界面
  - 左侧：风扇列表，可选中
  - 右侧：所选风扇的控制面板（模式切换 + 滑块/曲线） + 温度传感器分组展示
  - 顶部：预设栏 + 「登录时启动」开关

### 三种风扇模式

| 模式 | 行为 |
|---|---|
| **自动** | 完全交回 macOS 控制（默认）。建议日常使用 |
| **固定 RPM** | 滑块手动定一个固定转速，比如想保持 2500 RPM 的静音点 |
| **曲线联动** | 选一个温度传感器，拖控制点定义"温度 → RPM"映射。引擎每秒插值 + 平滑 + 阈值下发 |

退出 App 时**自动恢复所有风扇为 Auto**，不会留下后遗症。

## 项目里程碑

| 里程碑 | 内容 | 状态 |
|--------|------|------|
| M1 | 工程骨架：菜单栏常驻 + 主窗口空壳 | ✅ |
| M2 | 通过 IOHIDEventSystemClient 读取并显示所有温度传感器 | ✅ |
| M3 | 通过 AppleSMC 读取风扇当前/最小/最大 RPM | ✅ |
| M4 | Helper（SMAppService）+ XPC 通道 + Helper 读 SMC 值回传 | ✅ |
| M5 | Helper 写入 SMC：固定 RPM 模式 + 退出恢复 Auto | ✅ |
| M6 | 曲线模式：传感器温度 → 目标 RPM 联动 + 拖拽曲线编辑器 | ✅ |
| M7 | 菜单栏自定义视图（实时温度/转速） + Popover | ✅ |
| M8 | 预设管理 / 登录启动 / AppIcon | ✅ |

## Helper（特权助手）

主 App 与 Helper 通过 XPC 协议通信，Helper 以 root 身份由 launchd 启动，负责读取/写入 SMC 风扇键。

```
MacFanCtrl.app
├── Contents/MacOS/MacFanCtrl              主 App
├── Contents/MacOS/MacFanCtrlHelper        Helper 可执行（命令行工具）
└── Contents/Library/LaunchDaemons/
    └── com.zhujun.macfanctrl.helper.plist 守护进程描述
```

主 App 启动后，UI 顶部 banner 提示「安装系统助手」。点击「安装」会调用 `SMAppService.daemon(plistName:).register()`，macOS 弹窗要求授权（首次），之后助手即可在后台运行。

### 开发期注意

`SMAppService.register()` 通常要求：
1. 主 App 与 Helper **都用同一 Apple Developer ID 证书签名**
2. Helper 的 Info.plist `SMAuthorizedClients` 列出主 App 的 code requirement

**Ad-hoc / 本机签名**下 `register()` 会返回 `Operation not permitted` 之类错误，这是正常的。这种情况可以手动加载 Helper（Release 里附带的 `install-helper.command` 就是做这一步）：

```bash
# 1. 把 daemon plist 复制到系统位置（需要管理员密码）
APP=/Applications/MacFanCtrl.app
sudo cp "$APP/Contents/Library/LaunchDaemons/com.zhujun.macfanctrl.helper.plist" \
        /Library/LaunchDaemons/

# 2. 加载并启动
sudo launchctl bootstrap system /Library/LaunchDaemons/com.zhujun.macfanctrl.helper.plist
sudo launchctl enable system/com.zhujun.macfanctrl.helper
sudo launchctl kickstart -k system/com.zhujun.macfanctrl.helper

# 3. 卸载（开发完后清理）
sudo launchctl bootout system /Library/LaunchDaemons/com.zhujun.macfanctrl.helper.plist
sudo rm /Library/LaunchDaemons/com.zhujun.macfanctrl.helper.plist
```

加载成功后再启动主 App，「安装」按钮上方应显示绿色「Helper 已连接」横幅。

## 关于私有 API 与签名

- 项目使用 `IOHIDEventSystemClient`（私有）与 `AppleSMCKeysEndpoint` IOKit 接口，**无法上架 Mac App Store**
- 仅供个人 / 学习 / 研究用途
- 个人使用：在 Xcode 里用本机签名（"Sign to Run Locally"）即可
- 分发：需要 Apple Developer ID 证书 + Notarization；填入 `project.yml` 的 `DEVELOPMENT_TEAM`

## 致谢

- [Macs Fan Control](https://crystalidea.com/macs-fan-control) — 优秀的同类商业软件，本项目在功能形态上深受其影响
- [SMCKit](https://github.com/beltex/SMCKit) — Intel SMC 协议参考实现
- Apple — 公开的 IOKit / ServiceManagement / SwiftUI / Combine 等 API

## 贡献

欢迎在 Issues 反馈：
- 你的 Mac 型号（`sysctl -n hw.model`）+ macOS 版本
- 暴露出的 SMC 键列表
- 风扇控制是否正常
- Bug / 功能建议

## 许可证

[MIT License](LICENSE) · © 2026 zhujun
