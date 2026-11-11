import AppKit
import SwiftUI

@main
@MainActor
struct RenderVersePlaybackDesigns {

  static func main() {
    do {
      try render()
    } catch {
      FileHandle.standardError.write(Data("Render failed: \(error)\n".utf8))
      exit(EXIT_FAILURE)
    }
  }

  private static func render() throws {
    guard CommandLine.arguments.count == 2 else {
      throw RenderError.expectedOutputDirectory
    }

    let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

    let width: CGFloat = 1040
    let scale: CGFloat = 2
    let locale = Locale(identifier: "ja_JP")
    let dynamicTypeSize = DynamicTypeSize.large
    let layoutDirection = LayoutDirection.leftToRight
    var imageSizes: [String] = []

    for (scheme, name) in [(ColorScheme.light, "light"), (.dark, "dark")] {
      let view = PlaybackDesignComparison()
        .environment(\.colorScheme, scheme)
        .environment(\.displayScale, scale)
        .environment(\.locale, locale)
        .environment(\.dynamicTypeSize, dynamicTypeSize)
        .environment(\.layoutDirection, layoutDirection)
        .frame(width: width)
        .background(scheme == .light ? Color.white : Color.black)

      let renderer = ImageRenderer(content: view)
      renderer.proposedSize = .init(width: width, height: nil)
      renderer.scale = scale

      guard let cgImage = renderer.cgImage,
        let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
      else {
        throw RenderError.cannotEncodePNG
      }

      let filename = "verse-playback-\(name).png"
      try png.write(to: output.appendingPathComponent(filename), options: .atomic)
      imageSizes.append("\(filename): \(cgImage.width)×\(cgImage.height) px")
      print("\(output.appendingPathComponent(filename).path) · \(cgImage.width)×\(cgImage.height)")
    }

    let conditions = """
      Renderer: SwiftUI.ImageRenderer on macOS (not iOS Simulator)
      View: PlaybackDesignComparison
      Width: \(Int(width)) pt
      Scale: \(Int(scale))
      Locale: \(locale.identifier)
      Dynamic Type: \(dynamicTypeSize)
      Layout direction: \(layoutDirection)
      \(imageSizes.joined(separator: "\n"))
      """
    try conditions.write(
      to: output.appendingPathComponent("render-info.txt"),
      atomically: true,
      encoding: .utf8
    )
  }

  private enum RenderError: Error {
    case expectedOutputDirectory
    case cannotEncodePNG
  }
}
