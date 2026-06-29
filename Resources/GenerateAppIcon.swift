import AppKit
import Foundation

// 生成应用图标的一次性工具脚本。
// 用法：swift Resources/GenerateAppIcon.swift
// 会把 1024×1024 PNG 渲染到 Assets.xcassets/AppIcon.appiconset/，
// 然后用 sips 派生出其它分辨率。

let outDir = "App/Resources/Assets.xcassets/AppIcon.appiconset"
let baseSize: CGFloat = 1024

let image = NSImage(size: NSSize(width: baseSize, height: baseSize))
image.lockFocus()

// 1) 圆角背景渐变（深蓝 → 紫）
let bgRect = NSRect(x: 0, y: 0, width: baseSize, height: baseSize)
let path = NSBezierPath(roundedRect: bgRect,
                        xRadius: baseSize * 0.225,
                        yRadius: baseSize * 0.225)
path.addClip()
let gradient = NSGradient(colors: [
    NSColor(red: 0.15, green: 0.35, blue: 0.85, alpha: 1.0),
    NSColor(red: 0.35, green: 0.20, blue: 0.65, alpha: 1.0),
])!
gradient.draw(in: bgRect, angle: 270)

// 2) 中央叠加 SF Symbol "fanblades.fill" 白色
let symbolSize = baseSize * 0.55
let symbolConfig = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
if let fan = NSImage(systemSymbolName: "fanblades.fill",
                     accessibilityDescription: nil)?
    .withSymbolConfiguration(symbolConfig) {

    // 把符号染白
    let tinted = NSImage(size: fan.size)
    tinted.lockFocus()
    fan.draw(in: NSRect(origin: .zero, size: fan.size))
    NSColor.white.set()
    NSRect(origin: .zero, size: fan.size).fill(using: .sourceIn)
    tinted.unlockFocus()

    let s = tinted.size
    let r = NSRect(
        x: (baseSize - s.width) / 2,
        y: (baseSize - s.height) / 2 - baseSize * 0.02, // 视觉居中略偏下
        width: s.width,
        height: s.height
    )
    tinted.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
}

image.unlockFocus()

// 写入 1024×1024 PNG
guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png1024 = rep.representation(using: .png, properties: [:]) else {
    print("ERR: cannot encode PNG")
    exit(1)
}

let fm = FileManager.default
try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)
let path1024 = "\(outDir)/icon-1024.png"
try png1024.write(to: URL(fileURLWithPath: path1024))
print("Wrote \(path1024)")

// sips 派生其它尺寸
let sizes: [(name: String, dim: Int)] = [
    ("icon-16.png",      16),
    ("icon-16@2x.png",   32),
    ("icon-32.png",      32),
    ("icon-32@2x.png",   64),
    ("icon-128.png",     128),
    ("icon-128@2x.png",  256),
    ("icon-256.png",     256),
    ("icon-256@2x.png",  512),
    ("icon-512.png",     512),
    ("icon-512@2x.png",  1024),
]
for s in sizes {
    let task = Process()
    task.launchPath = "/usr/bin/sips"
    task.arguments = ["-z", "\(s.dim)", "\(s.dim)", path1024, "--out", "\(outDir)/\(s.name)"]
    task.standardOutput = Pipe()
    task.standardError = Pipe()
    try task.run()
    task.waitUntilExit()
    print("Wrote \(outDir)/\(s.name)")
}
print("Done.")
