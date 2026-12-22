import AppKit
import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".icon-build")
let iconset = root.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(Int, String)] = [
    (16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"),
    (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"),
    (512, "512x512"), (1024, "512x512@2x")
]

for (px, name) in variants {
    let size = CGFloat(px)
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let inset = size * 0.08
    let path = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2),
                            xRadius: size * 0.2, yRadius: size * 0.2)
    NSColor(calibratedRed: 0.12, green: 0.48, blue: 0.96, alpha: 1).setFill()
    path.fill()
    let check = NSBezierPath()
    check.lineWidth = size * 0.08
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    check.move(to: NSPoint(x: size * 0.30, y: size * 0.52))
    check.line(to: NSPoint(x: size * 0.44, y: size * 0.36))
    check.line(to: NSPoint(x: size * 0.72, y: size * 0.66))
    NSColor.white.setStroke()
    check.stroke()
    image.unlockFocus()
    if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: iconset.appendingPathComponent("icon_\(name).png"))
    }
}
print(iconset.path)
