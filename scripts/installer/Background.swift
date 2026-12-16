import AppKit

// Finder supplies the two draggable icons and their labels. Leave that band clear.
let artwork = NSImage(contentsOfFile: CommandLine.arguments[1])!
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let size = NSSize(width: 640, height: 400)

func drawWindow() {
    let bounds = NSRect(origin: .zero, size: size)
    artwork.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
    let mist = NSColor(srgbRed: 0.965, green: 0.983, blue: 0.979, alpha: 1)
    let gradient = NSGradient(colorsAndLocations:
        (mist.withAlphaComponent(0.05), 0), (mist.withAlphaComponent(0.27), 0.17),
        (mist.withAlphaComponent(0.93), 0.39), (mist.withAlphaComponent(0.98), 0.70),
        (mist.withAlphaComponent(0.92), 1))!
    gradient.draw(in: bounds, angle: 90)

    func centered(_ text: String, top: CGFloat, font: NSFont, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let extent = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: (size.width - extent.width) / 2, y: size.height - top - extent.height),
                  withAttributes: attrs)
    }
    centered("安装日笺", top: 31, font: .systemFont(ofSize: 26, weight: .bold),
             color: NSColor(srgbRed: 0.10, green: 0.19, blue: 0.20, alpha: 1))
    centered("将左侧的日笺拖到右侧的「应用程序」文件夹", top: 75,
             font: .systemFont(ofSize: 15, weight: .medium),
             color: NSColor(srgbRed: 0.28, green: 0.38, blue: 0.39, alpha: 1))

    let arrow = NSBezierPath()
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: .init(x: 287, y: 227))
    arrow.line(to: .init(x: 353, y: 227))
    arrow.move(to: .init(x: 339, y: 241))
    arrow.line(to: .init(x: 353, y: 227))
    arrow.line(to: .init(x: 339, y: 213))
    NSColor(srgbRed: 0.05, green: 0.49, blue: 0.43, alpha: 1).setStroke()
    arrow.stroke()
}

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640 * scale, pixelsHigh: 400 * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    drawWindow()
    NSGraphicsContext.restoreGraphicsState()
    let name = scale == 1 ? "window.png" : "window@2x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
}
