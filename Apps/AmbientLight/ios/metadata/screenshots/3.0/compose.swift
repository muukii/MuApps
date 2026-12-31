// Builds the App Store artwork from raw/.  Usage: swift compose.swift <this folder>
import AppKit

struct Slide { let shot: String; let accent: UInt32; let background: UInt32; let en: [String]; let ja: [String] }  // [title, body]
let slides = [
  Slide(shot: "01-sunset1", accent: 0xF5A05A, background: 0x130F22,
    en: ["The sky’s light,\nin your room.", "It follows the real sun and moon,\nthrough the day and night."],
    ja: ["いまの空の光を、\n部屋に。", "実際の太陽と月に合わせて、\n昼も夜も光が移り変わります。"]),
  Slide(shot: "02-noon", accent: 0x9CC4DE, background: 0x101A21,
    en: ["Daylight,\nsoft and clear.", "The color changes\nwith the height of the sun."],
    ja: ["昼は、\n澄んだ空の色。", "太陽の高さに合わせて、\n光の色が変わります。"]),
  Slide(shot: "03-night", accent: 0x8FA9DC, background: 0x0B0F1C,
    en: ["Moonlight,\nafter dark.", "It follows the moon’s phase\nand its place in the sky."],
    ja: ["夜は、\n静かな月明かり。", "月の満ち欠けと、\n空での位置に合わせて変わります。"]),
  Slide(shot: "04-sides", accent: 0xF2804A, background: 0x140D1F,
    en: ["Choose how\nthe light falls.", "Border or Sides.\nFull screen or a capsule."],
    ja: ["光のかたちを、\n選べる。", "光はBorderとSidesの2種類。\n全画面にも、カプセルにも。"]),
  Slide(shot: "05-panel", accent: 0xF08A5D, background: 0x0C1424,
    en: ["Brightness and time,\nat your fingertips.", "Slide to any hour of the sky.\nTimer: 15 min, 30 min or 1 hour."],
    ja: ["明るさも時刻も、\n指でなぞって。", "左で明るさ、右で空の時刻を変えられます。\nタイマーは15分、30分、1時間。"]),
  Slide(shot: "06-poster", accent: 0xF0B45C, background: 0x14131C,
    en: ["Make a poster\nof the moment.", "Twelve layouts, for Stories and posts.\nShare it, or save it to Photos."],
    ja: ["その瞬間を、\nポスターに。", "レイアウトは12種類。\n共有も、写真への保存もできます。"]),
]

struct Device { let raw: String; let folder: String; let canvas: CGSize; let margin, title, body, label: CGFloat
  let labelTop, titleTop, bodyTop, top, screenHeight, bezel, corner: CGFloat; let hasIsland: Bool }
let devices = [
  Device(raw: "iphone", folder: "iphone-6.5", canvas: .init(width: 1242, height: 2688), margin: 96, title: 100, body: 46, label: 48,
    labelTop: 96, titleTop: 226, bodyTop: 540, top: 770, screenHeight: 1770, bezel: 26, corner: 118, hasIsland: true),
  Device(raw: "ipad", folder: "ipad-13", canvas: .init(width: 2064, height: 2752), margin: 160, title: 124, body: 56, label: 58,
    labelTop: 110, titleTop: 236, bodyTop: 608, top: 870, screenHeight: 1720, bezel: 42, corner: 40, hasIsland: false),
]

func color(_ v: UInt32) -> NSColor {
  NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
}
func font(_ size: CGFloat, bold: Bool, ja: Bool) -> NSFont {
  ja ? NSFont(name: bold ? "HiraginoSans-W6" : "HiraginoSans-W3", size: size)! : .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
for device in devices {
  for (locale, ja) in [("en-US", false), ("ja", true)] {
    let folder = root.appending(path: "\(locale)/\(device.folder)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for slide in slides {
      let W = device.canvas.width, H = device.canvas.height
      let context = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
      context.interpolationQuality = .high
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
      func rect(_ x: CGFloat, _ top: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { .init(x: x, y: H - top - h, width: w, height: h) }
      func fill(_ r: CGRect, _ radius: CGFloat, _ c: NSColor) { c.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill() }
      func text(_ s: String, _ f: NSFont, _ c: NSColor, top: CGFloat, line: CGFloat) {
        let style = NSMutableParagraphStyle(); style.minimumLineHeight = line; style.maximumLineHeight = line
        let string = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: style])
        precondition(string.size().width <= W - device.margin * 2, "Too wide: \(s)")
        string.draw(in: rect(device.margin, top, W - device.margin * 2, line * 2 + 20))
      }

      color(slide.background).setFill(); CGRect(origin: .zero, size: device.canvas).fill()
      let copy = ja ? slide.ja : slide.en
      text("Dusklit", font(device.label, bold: true, ja: false), color(slide.accent), top: device.labelTop, line: device.label * 1.3)
      text(copy[0], font(device.title * (ja ? 0.94 : 1), bold: true, ja: ja), color(0xF6F1EA), top: device.titleTop, line: device.title * 1.36)
      text(copy[1], font(device.body * (ja ? 0.94 : 1), bold: false, ja: ja), color(0xF6F1EA).withAlphaComponent(0.72), top: device.bodyTop, line: device.body * 1.5)

      let source = NSBitmapImageRep(data: try! Data(contentsOf: root.appending(path: "raw/\(device.raw)-\(slide.shot).jpg")))!.cgImage!
      let h = device.screenHeight, w = (h * CGFloat(source.width) / CGFloat(source.height)).rounded(), x = ((W - w) / 2).rounded()
      let b = device.bezel, screen = rect(x, device.top + b, w, h)
      fill(screen.insetBy(dx: -b, dy: -b), device.corner + b, color(0x5C5C60))
      fill(screen.insetBy(dx: -b + 4, dy: -b + 4), device.corner + b - 4, color(0x050506))
      context.saveGState()
      NSBezierPath(roundedRect: screen, xRadius: device.corner, yRadius: device.corner).addClip()
      context.draw(source, in: screen)
      context.restoreGState()
      if device.hasIsland {  // The captures show the system's island only sometimes, so the frame draws it.
        let k = w / 722; fill(rect(x + 283 * k, device.top + b + 23 * k, 155 * k, 60 * k), 30 * k, .black)
      }

      let out = NSBitmapImageRep(cgImage: context.makeImage()!)
      try! out.representation(using: .jpeg, properties: [.compressionFactor: 0.95])!
        .write(to: folder.appending(path: "\(slide.shot.replacingOccurrences(of: "sunset1", with: "sunset")).jpg"))
    }
  }
}
