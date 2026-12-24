// App 图标「三轨 P」：三条光轨（三路 CAN）弯成字母 P，每套配色三种颜色。
// 构建：xcrun swiftc -parse-as-library build/tools/make_icon.swift -o .derived/make-icon
// 运行（在仓库根目录）：./.derived/make-icon
// 写入 P4CANCompanion/Assets.xcassets：各套 appiconset（默认 / 深色 / 着色）与设置页用的预览图
// 底色和线条按整行纯色绘制：系统渐变带抖动噪点，无损压缩后每张图会大十倍
import AppKit
import SwiftUI

typealias RGB = SIMD3<Double>

struct Palette {
    let name: String
    /// 外、中、内三条光轨
    let tracks: [RGB]
    let dot: RGB
    var light = false
    /// 浅色款在深色外观下改用的光轨颜色
    var darkTracks: [RGB]?

    static let all: [Palette] = [
        Palette(name: "AppIcon", tracks: [RGB(0.12, 0.42, 1), RGB(0.08, 0.76, 1), RGB(0.45, 0.98, 0.84)], dot: RGB(1, 1, 1)),
        Palette(name: "AppIcon-Racing", tracks: [RGB(0.10, 0.66, 1), RGB(0.96, 0.97, 1), RGB(1, 0.20, 0.22)], dot: RGB(0.04, 0.05, 0.07)),
        Palette(name: "AppIcon-Signal", tracks: [RGB(0.08, 0.72, 1), RGB(0.22, 0.90, 0.48), RGB(1, 0.60, 0.10)], dot: RGB(1, 1, 1)),
        Palette(name: "AppIcon-Ember", tracks: [RGB(1, 0.22, 0.20), RGB(1, 0.52, 0.10), RGB(1, 0.82, 0.22)], dot: RGB(1, 1, 1)),
        Palette(name: "AppIcon-Stealth", tracks: [RGB(0.95, 0.96, 0.98), RGB(0.56, 0.59, 0.64), RGB(1, 0.20, 0.20)], dot: RGB(0.04, 0.05, 0.07)),
        Palette(name: "AppIcon-Daylight", tracks: [RGB(0.09, 0.12, 0.22), RGB(0.05, 0.50, 1), RGB(1, 0.32, 0.22)], dot: RGB(1, 1, 1), light: true,
                darkTracks: [RGB(0.80, 0.84, 0.94), RGB(0.05, 0.50, 1), RGB(1, 0.32, 0.22)]),
    ]
}

enum Look: CaseIterable {
    case standard, dark, tinted
    var suffix: String { self == .standard ? "" : self == .dark ? "-Dark" : "-Tinted" }
}

func color(_ c: RGB) -> Color {
    let q = (c * 255).rounded(.toNearestOrEven) / 255
    return Color(red: q.x, green: q.y, blue: q.z)
}

/// 一条光轨：竖笔向上，圆角转入弧形，回到竖笔旁。
func track(_ k: Int) -> Path {
    let d = CGFloat(k) * 80
    let left = 262 + d, top = 196 + d, radius = 222 - d, corner = 150 - d * 0.62
    let cx: CGFloat = 560, cy: CGFloat = 418
    var p = Path()
    p.move(to: CGPoint(x: left, y: 836))
    p.addLine(to: CGPoint(x: left, y: top + corner))
    p.addQuadCurve(to: CGPoint(x: left + corner, y: top), control: CGPoint(x: left, y: top))
    p.addLine(to: CGPoint(x: cx, y: top))
    p.addArc(center: CGPoint(x: cx, y: cy), radius: radius, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
    p.addLine(to: tail(k))
    return p
}

func tail(_ k: Int) -> CGPoint { CGPoint(x: 500 + CGFloat(k) * 8, y: 640 - CGFloat(k) * 80) }

struct IconArt: View {
    let palette: Palette
    let look: Look

    private var background: (RGB, RGB) {
        switch look {
        case .tinted: return (RGB(0, 0, 0), RGB(0, 0, 0))
        case .dark: return (RGB(0.055, 0.06, 0.08), RGB(0.005, 0.005, 0.01))
        case .standard: return palette.light ? (RGB(1, 1, 1), RGB(0.90, 0.91, 0.93)) : (RGB(0.09, 0.10, 0.13), RGB(0.02, 0.02, 0.03))
        }
    }

    private func tone(_ k: Int) -> RGB {
        switch look {
        case .tinted: return RGB(repeating: [1, 0.80, 0.60][k])
        case .dark: return (palette.darkTracks ?? palette.tracks)[k]
        case .standard: return palette.tracks[k]
        }
    }

    var body: some View {
        Canvas { g, _ in
            for y in 0..<1024 {
                let t = Double(y) / 1023
                g.fill(Path(CGRect(x: 0, y: y, width: 1024, height: 1)), with: .color(color(background.0 + (background.1 - background.0) * t)))
            }
            for k in 0..<3 {
                var line = g
                line.clip(to: track(k).strokedPath(StrokeStyle(lineWidth: 50, lineCap: .round)))
                let base = tone(k)
                for y in 160..<870 {
                    // 上亮下暗
                    let t = Double(y - 160) / 710
                    let lit = t < 0.45 ? base + (RGB(1, 1, 1) - base) * 0.18 * (1 - t / 0.45) : base * (1 - 0.16 * (t - 0.45) / 0.55)
                    line.fill(Path(CGRect(x: 200, y: y, width: 640, height: 1)), with: .color(color(lit)))
                }
                let c = tail(k)
                let dot = look == .tinted ? RGB(0, 0, 0) : palette.dot
                g.fill(Path(ellipseIn: CGRect(x: c.x - 17, y: c.y - 17, width: 34, height: 34)), with: .color(color(dot)))
            }
        }
        .frame(width: 1024, height: 1024)
    }
}

@main
struct MakeIcon {
    static let assets = URL(fileURLWithPath: "P4CANCompanion/Assets.xcassets", isDirectory: true)

    /// 图标不能带 alpha 通道。
    @MainActor static func render(_ palette: Palette, _ look: Look, pixels: Int) -> Data {
        let renderer = ImageRenderer(content: IconArt(palette: palette, look: look))
        renderer.isOpaque = true
        guard let image = renderer.cgImage,
              let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            fatalError("渲染失败：\(palette.name)\(look.suffix)")
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    }

    static func write(_ images: [[String: Any]], to folder: URL) throws {
        let json: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
            .write(to: folder.appendingPathComponent("Contents.json"))
    }

    @MainActor static func main() throws {
        for palette in Palette.all {
            let set = assets.appendingPathComponent(palette.name + ".appiconset", isDirectory: true)
            try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
            var images: [[String: Any]] = []
            for look in Look.allCases {
                let file = palette.name + look.suffix + ".png"
                try render(palette, look, pixels: 1024).write(to: set.appendingPathComponent(file))
                var entry: [String: Any] = ["filename": file, "idiom": "universal", "platform": "ios", "size": "1024x1024"]
                if look != .standard { entry["appearances"] = [["appearance": "luminosity", "value": look == .dark ? "dark" : "tinted"]] }
                images.append(entry)
            }
            try write(images, to: set)

            let preview = assets.appendingPathComponent(palette.name + "-Preview.imageset", isDirectory: true)
            try FileManager.default.createDirectory(at: preview, withIntermediateDirectories: true)
            try render(palette, .standard, pixels: 216).write(to: preview.appendingPathComponent("preview.png"))
            try write([["filename": "preview.png", "idiom": "universal", "scale": "3x"]], to: preview)
        }
    }
}
