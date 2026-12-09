// Помощник для scripts/screenshots.sh (картинки для README).
//   swift scripts/screenshot-tools.swift window-id <pid>                  — номер первого обычного окна процесса
//   swift scripts/screenshot-tools.swift crop <in.png> <out.png> <высота>  — обрезать снизу до высоты (пиксели),
//                                                                          скруглить углы, ужать до ширины 1600
import CoreGraphics
import Foundation
import ImageIO

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

let args = CommandLine.arguments
switch (args.count > 1 ? args[1] : "", args.count) {
case ("window-id", 3):
    guard let pid = Int32(args[2]) else { fail("bad pid") }
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    guard let window = windows.first(where: {
        ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
    }), let number = window[kCGWindowNumber as String] as? Int else { fail("window not found") }
    print(number)

case ("crop", 5):
    guard let height = Int(args[4]),
          let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("cannot read \(args[2])") }
    let scale = min(1, 1600 / Double(image.width))
    let cropHeight = min(height, image.height)
    let width = Int(Double(image.width) * scale), outHeight = Int(Double(cropHeight) * scale)
    guard let cropped = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: cropHeight)),
          let context = CGContext(data: nil, width: width, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("cannot crop") }
    let rect = CGRect(x: 0, y: 0, width: width, height: outHeight)
    let radius = 22 * scale
    context.interpolationQuality = .high
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.clip()
    context.draw(cropped, in: rect)
    guard let result = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[3]) as CFURL, "public.png" as CFString, 1, nil)
    else { fail("cannot write \(args[3])") }
    CGImageDestinationAddImage(destination, result, nil)
    if !CGImageDestinationFinalize(destination) { fail("cannot write \(args[3])") }

default:
    fail("usage: screenshot-tools.swift window-id <pid> | crop <in> <out> <height>")
}
