// Draws App/AppIcon.icns:  swift scripts/make-icon.swift
import AppKit

let set = FileManager.default.temporaryDirectory.appendingPathComponent("Sotto-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(pixels) / 1024
    let tile = NSBezierPath(
        roundedRect: NSRect(x: 100 * scale, y: 100 * scale, width: 824 * scale, height: 824 * scale), xRadius: 185 * scale, yRadius: 185 * scale)
    NSGradient(
        starting: NSColor(srgbRed: 0.17, green: 0.18, blue: 0.21, alpha: 1), ending: NSColor(srgbRed: 0.06, green: 0.07, blue: 0.09, alpha: 1))!
        .draw(in: tile, angle: -90)
    // A waveform that fades to a whisper.
    let heights: [CGFloat] = [240, 520, 340, 180, 84]
    for (index, height) in heights.enumerated() {
        NSColor(srgbRed: 1, green: 0.71, blue: 0.33, alpha: 1 - CGFloat(index) * 0.1).setFill()
        let bar = NSRect(x: (214 + CGFloat(index) * 128) * scale, y: (512 - height / 2) * scale, width: 84 * scale, height: height * scale)
        NSBezierPath(roundedRect: bar, xRadius: 42 * scale, yRadius: 42 * scale).fill()
    }
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", "App/AppIcon.icns"])
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
