// Рисует фон окна образа диска (DMG): кофейный градиент и стрелка от приложения к «Программам».
// Запуск: swift scripts/make-dmg-background.swift <папка> → background.png (640×400) и background@2x.png.
// Склеить в один TIFF для Retina: tiffutil -cathidpicheck background.png background@2x.png -out background.tiff
//
// Тон фона — средний: подписи иконок Finder рисует чёрным в светлой теме и белым в тёмной,
// и на таком фоне читаются оба варианта.
import AppKit

let width: CGFloat = 640, height: CGFloat = 400
// Центры иконок (от верхнего левого угла, как в Finder) — те же числа в scripts/make-dmg-layout.sh.
let appCenter = CGPoint(x: 170, y: 190), applicationsCenter = CGPoint(x: 470, y: 190)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func render(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)  // точки, а не пиксели: так TIFF знает, что второй слой — @2x
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let bounds = NSRect(x: 0, y: 0, width: width, height: height)

    // Фон: тёплый кофейный градиент сверху вниз и мягкий светлый блик в центре.
    NSGradient(colors: [color(0xA98163), color(0x8C6449)])!.draw(in: bounds, angle: -90)
    NSGradient(colors: [color(0xFFFFFF, 0.14), color(0xFFFFFF, 0)])!
        .draw(fromCenter: NSPoint(x: width / 2, y: height * 0.55), radius: 0,
              toCenter: NSPoint(x: width / 2, y: height * 0.55), radius: width * 0.6, options: [])

    // Стрелка между иконками (иконки 128 точек; y в AppKit — снизу).
    let y = height - appCenter.y
    let start = appCenter.x + 88, end = applicationsCenter.x - 88
    let cream = color(0xF7ECDD, 0.92)
    let shadow = NSShadow()
    shadow.shadowColor = color(0x3B2416, 0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -2)
    shadow.shadowBlurRadius = 6
    // Тень — одна на всю стрелку: рисуем линию и наконечник в общем прозрачном слое.
    let context = NSGraphicsContext.current!.cgContext
    shadow.set()
    context.beginTransparencyLayer(auxiliaryInfo: nil)

    // Дуга: выходит вверх от приложения и входит в наконечник горизонтально.
    let shaft = NSBezierPath()
    shaft.move(to: NSPoint(x: start, y: y - 6))
    shaft.curve(to: NSPoint(x: end - 20, y: y + 6),
                controlPoint1: NSPoint(x: start + 50, y: y + 40), controlPoint2: NSPoint(x: end - 70, y: y + 6))
    shaft.lineWidth = 7
    shaft.lineCapStyle = .round
    cream.setStroke()
    shaft.stroke()

    let head = NSBezierPath()
    head.move(to: NSPoint(x: end + 6, y: y + 6))
    head.line(to: NSPoint(x: end - 24, y: y + 23))
    head.line(to: NSPoint(x: end - 18, y: y + 6))
    head.line(to: NSPoint(x: end - 24, y: y - 11))
    head.close()
    head.lineJoinStyle = .round
    head.lineWidth = 3
    cream.setFill()
    head.fill()
    head.stroke()

    context.endTransparencyLayer()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
try render(scale: 1).write(to: out.appendingPathComponent("background.png"))
try render(scale: 2).write(to: out.appendingPathComponent("background@2x.png"))
