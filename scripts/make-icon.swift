import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// 三端共用应用图标（macOS / iOS / Web）：
//   - 背景：#1F7AF5（sRGB 0.12, 0.48, 0.96）
//   - 白色对勾：线宽 8%，圆头圆角，坐标与原始 macOS 图标一致
//   - macOS / Web favicon：透明底圆角方块（内缩 8%，圆角 20%）
//   - iOS / apple-touch-icon / PWA：满版不透明方块，由系统按平台规范裁切
//
// 用法：
//   swift scripts/make-icon.swift <输出目录>   生成 macOS AppIcon.iconset
//   swift scripts/make-icon.swift --sync       同步生成仓库内 iOS / Web 图标资源

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let backgroundCGColor = CGColor(srgbRed: 0.12, green: 0.48, blue: 0.96, alpha: 1)
let whiteCGColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
let insetRatio: CGFloat = 0.08
let cornerRatio: CGFloat = 0.2
let checkRatio: CGFloat = 0.08

enum IconStyle {
    case rounded
    case fullBleed
}

func renderPNG(pixels: Int, style: IconStyle) -> Data? {
    let opaque = style == .fullBleed
    // 满版图标用于 iOS / apple-touch-icon / PWA：不输出 alpha 通道（App Store 禁止透明）。
    let bitmapInfo: UInt32 = opaque
        ? CGImageAlphaInfo.noneSkipLast.rawValue
        : CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else { return nil }

    let size = CGFloat(pixels)
    context.setFillColor(backgroundCGColor)
    switch style {
    case .rounded:
        let inset = size * insetRatio
        let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
        let radius = size * cornerRatio
        let background = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.addPath(background)
        context.fillPath()
    case .fullBleed:
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    }

    context.setStrokeColor(whiteCGColor)
    context.setLineWidth(size * checkRatio)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: size * 0.30, y: size * 0.52))
    context.addLine(to: CGPoint(x: size * 0.44, y: size * 0.36))
    context.addLine(to: CGPoint(x: size * 0.72, y: size * 0.66))
    context.strokePath()

    guard let image = context.makeImage() else { return nil }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data, UTType.png.identifier as CFString, 1, nil
    ) else { return nil }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
}

func writePNG(_ data: Data?, to url: URL) throws {
    guard let data else { throw NSError(domain: "make-icon", code: 1,
                                        userInfo: [NSLocalizedDescriptionKey: "无法生成图标 \(url.lastPathComponent)"]) }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url)
}

func writeMacIconset(to iconset: URL) throws {
    try? FileManager.default.removeItem(at: iconset)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    let variants: [(Int, String)] = [
        (16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"),
        (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"),
        (512, "512x512"), (1024, "512x512@2x")
    ]
    for (px, name) in variants {
        try writePNG(renderPNG(pixels: px, style: .rounded),
                     to: iconset.appendingPathComponent("icon_\(name).png"))
    }
}

func faviconSVG() -> String {
    // 与位图同一套参数：1024 画布，内缩 8%，圆角 20%，对勾线宽 8%。
    // NS 坐标系原点在左下，SVG 原点在左上，因此 y 需按 1024 - y 翻转。
    let inset = 1024 * Double(insetRatio)
    let side = 1024 - inset * 2
    let radius = 1024 * Double(cornerRatio)
    let stroke = 1024 * Double(checkRatio)
    func svgY(_ ratio: Double) -> Double { (1 - ratio) * 1024 }
    let start = (x: 0.30 * 1024, y: svgY(0.52))
    let corner = (x: 0.44 * 1024, y: svgY(0.36))
    let end = (x: 0.72 * 1024, y: svgY(0.66))
    return """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" role="img" aria-label="Todo">
      <rect x="\(String(format: "%.2f", inset))" y="\(String(format: "%.2f", inset))" width="\(String(format: "%.2f", side))" height="\(String(format: "%.2f", side))" rx="\(String(format: "%.2f", radius))" fill="#1f7af5"/>
      <path d="M\(String(format: "%.2f", start.x)) \(String(format: "%.2f", start.y)) L\(String(format: "%.2f", corner.x)) \(String(format: "%.2f", corner.y)) L\(String(format: "%.2f", end.x)) \(String(format: "%.2f", end.y))" fill="none" stroke="#ffffff" stroke-width="\(String(format: "%.2f", stroke))" stroke-linecap="round" stroke-linejoin="round"/>
    </svg>
    """
}

func syncRepoIcons() throws {
    let scriptURL = URL(fileURLWithPath: #filePath).standardizedFileURL
    let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()

    // iOS：AppIcon 需要 1024 不透明满版（系统负责圆角裁切）。
    let xcassets = repoRoot.appendingPathComponent("iOS/TodoIOS/Assets.xcassets")
    let appIconSet = xcassets.appendingPathComponent("AppIcon.appiconset")
    try writePNG(renderPNG(pixels: 1024, style: .fullBleed),
                 to: appIconSet.appendingPathComponent("AppIcon-1024.png"))
    let contents = """
    {
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }
    """
    try (contents + "\n").write(to: xcassets.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    let appIconContents = """
    {
      "images" : [
        {
          "filename" : "AppIcon-1024.png",
          "idiom" : "universal",
          "platform" : "ios",
          "size" : "1024x1024"
        }
      ],
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }
    """
    try (appIconContents + "\n").write(to: appIconSet.appendingPathComponent("Contents.json"),
                                       atomically: true, encoding: .utf8)

    // Web：SVG favicon + PNG favicon + apple-touch-icon + PWA 图标 + manifest。
    let webPublic = repoRoot.appendingPathComponent("web/public")
    try FileManager.default.createDirectory(at: webPublic, withIntermediateDirectories: true)
    try (faviconSVG() + "\n").write(to: webPublic.appendingPathComponent("favicon.svg"),
                                    atomically: true, encoding: .utf8)
    try writePNG(renderPNG(pixels: 32, style: .rounded),
                 to: webPublic.appendingPathComponent("favicon-32x32.png"))
    try writePNG(renderPNG(pixels: 180, style: .fullBleed),
                 to: webPublic.appendingPathComponent("apple-touch-icon.png"))
    try writePNG(renderPNG(pixels: 192, style: .fullBleed),
                 to: webPublic.appendingPathComponent("icon-192.png"))
    try writePNG(renderPNG(pixels: 512, style: .fullBleed),
                 to: webPublic.appendingPathComponent("icon-512.png"))
    let manifest = """
    {
      "name": "Todo",
      "short_name": "Todo",
      "start_url": "./",
      "display": "standalone",
      "background_color": "#ffffff",
      "theme_color": "#1f7af5",
      "icons": [
        {
          "src": "./icon-192.png",
          "sizes": "192x192",
          "type": "image/png",
          "purpose": "any maskable"
        },
        {
          "src": "./icon-512.png",
          "sizes": "512x512",
          "type": "image/png",
          "purpose": "any maskable"
        }
      ]
    }
    """
    try (manifest + "\n").write(to: webPublic.appendingPathComponent("manifest.webmanifest"),
                                atomically: true, encoding: .utf8)
    print("Synced app icons to iOS/TodoIOS/Assets.xcassets/AppIcon.appiconset and web/public")
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    if arguments.first == "--sync" {
        try syncRepoIcons()
    } else {
        let root = URL(fileURLWithPath: arguments.first ?? ".icon-build")
        let iconset = root.appendingPathComponent("AppIcon.iconset")
        try writeMacIconset(to: iconset)
        print(iconset.path)
    }
} catch {
    FileHandle.standardError.write(Data("make-icon: \(error.localizedDescription)\n".utf8))
    exit(1)
}
