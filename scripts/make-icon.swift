// Рисует иконку приложения (чашка на тёплом градиенте) и собирает Resources/AppIcon.icns.
// Запуск: swift scripts/make-icon.swift <путь к Resources>
// iPhone: swift scripts/make-icon.swift --ios <путь к AppIcon.png> — квадрат 1024 без прозрачности
// (углы скругляет сама iOS).
import AppKit

func render(_ size: Int, ios: Bool = false) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS: скруглённый квадрат с отступом ~10%. iOS: весь квадрат.
    let inset = ios ? 0 : s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = ios ? 0 : rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGradient(colors: [NSColor(red: 0.55, green: 0.33, blue: 0.20, alpha: 1),
                        NSColor(red: 0.30, green: 0.17, blue: 0.10, alpha: 1)])!
        .draw(in: path, angle: -90)

    if let symbol = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: s * 0.42, weight: .medium)) {
        let tinted = NSImage(size: symbol.size, flipped: false) { r in
            symbol.draw(in: r)
            NSColor(white: 1, alpha: 0.95).set()
            r.fill(using: .sourceAtop)
            return true
        }
        let origin = NSPoint(x: (s - tinted.size.width) / 2, y: (s - tinted.size.height) / 2 - s * 0.01)
        tinted.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
    }

    NSGraphicsContext.restoreGraphicsState()
    guard ios else { return rep.representation(using: .png, properties: [:])! }
    // Без альфа-канала: иконки iOS должны быть непрозрачными.
    let image = rep.cgImage!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

if CommandLine.arguments.dropFirst().first == "--ios" {
    let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst(2).first ?? "AppIcon.png")
    try render(1024, ios: true).write(to: output)
    exit(0)
}

let resources = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try task.run()
task.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
exit(task.terminationStatus)
