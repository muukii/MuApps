#if DEBUG
import QuartzCore
import UIKit

/// Debug-only measurement of the display's EDR state while a scene is on screen.
///
/// Enable with the launch argument `-CalmLightHDRProbe YES`. The probe prints
/// the screen's brightness and EDR headroom twice per second, and dumps the
/// SwiftUI drawing layers and any layer with dynamic-range configuration a few
/// seconds after launch. Add `-CalmLightBrightnessSweep YES` to step the screen
/// brightness through a fixed sequence, record how the available headroom
/// responds, and then restore the original brightness.
///
/// A scene renders in EDR when the headroom rises as the brightness falls,
/// up to `LightExposure.requestedHeadroom`. Run it on a physical device, since
/// the Simulator reports no EDR headroom:
///
///     xcrun devicectl device process launch --device <id> --console \
///       --terminate-existing app.muukii.ambientlight -- \
///       -CalmLightHDRProbe YES -CalmLightBrightnessSweep YES \
///       -hasSeenLightIntroduction YES -currentPage 0
@MainActor
enum HDRProbe {

  static var isEnabled: Bool {
    UserDefaults.standard.bool(forKey: "CalmLightHDRProbe")
  }

  private static var task: Task<Void, Never>?

  static func start(in window: UIWindow) {
    guard isEnabled, task == nil else { return }
    let sweeps = UserDefaults.standard.bool(forKey: "CalmLightBrightnessSweep")

    print("[HDRProbe] start sweep=\(sweeps)")
    task = Task { @MainActor [weak window] in
      let start = ContinuousClock.now
      var nextDump: [Double] = [3]
      let sweepLevels: [CGFloat] = [1.0, 0.6, 0.3, 0.1, 0.0]
      let sweepStart: Double = 5
      let sweepStep: Double = 5
      var appliedSweepIndex = -1
      let originalBrightness = window?.windowScene?.screen.brightness

      while !Task.isCancelled {
        guard let window, let screen = window.windowScene?.screen else { return }
        let elapsed = (ContinuousClock.now - start) / .seconds(1)

        if sweeps, elapsed >= sweepStart {
          let index = Int((elapsed - sweepStart) / sweepStep)
          if index < sweepLevels.count, index != appliedSweepIndex {
            appliedSweepIndex = index
            screen.brightness = sweepLevels[index]
            print("[HDRProbe] set brightness=\(sweepLevels[index])")
          } else if index >= sweepLevels.count, let originalBrightness {
            screen.brightness = originalBrightness
            print("[HDRProbe] sweep finished, restored brightness=\(originalBrightness)")
            return
          }
        }

        print(String(
          format: "[HDRProbe] t=%.1f brightness=%.3f current=%.3f potential=%.3f",
          elapsed,
          screen.brightness,
          screen.currentEDRHeadroom,
          screen.potentialEDRHeadroom
        ))

        if let dumpTime = nextDump.first, elapsed >= dumpTime {
          nextDump.removeFirst()
          dumpLayers(window.layer, depth: 0)
        }

        try? await Task.sleep(for: .milliseconds(500))
      }
    }
  }

  private static func dumpLayers(_ layer: CALayer, depth: Int) {
    let size = layer.bounds.size
    let range = layer.preferredDynamicRange
    let isInteresting = range != .standard
      || layer.contentsHeadroom != 0
      || layer is CAMetalLayer
      || "\(type(of: layer))".hasPrefix("RB")

    if isInteresting {
      var line = String(repeating: "  ", count: depth)
      line += "\(type(of: layer)) \(Int(size.width))x\(Int(size.height))"
      line += " range=\(range.rawValue)"
      line += " contentsHeadroom=\(layer.contentsHeadroom)"
      line += " format=\(layer.contentsFormat.rawValue)"
      line += " toneMap=\(layer.toneMapMode.rawValue)"
      if let contents = layer.contents {
        line += " contents=\(CFCopyTypeIDDescription(CFGetTypeID(contents as CFTypeRef)) as String)"
      }
      if let metal = layer as? CAMetalLayer {
        line += " pixelFormat=\(metal.pixelFormat.rawValue)"
        line += " colorspace=\(metal.colorspace?.name as String? ?? "nil")"
      }
      print("[HDRProbe] layer " + line)
    }

    for sublayer in layer.sublayers ?? [] {
      dumpLayers(sublayer, depth: depth + 1)
    }
  }
}
#endif

#if DEBUG
import SwiftUI

/// A patch of candle color at exactly SDR white, for judging HDR by eye.
///
/// Enable with `-CalmLightHDRReference YES`. If the center of a light looks
/// brighter than this patch, the light is being displayed above SDR white.
struct HDRReferencePatch: View {

  static var isEnabled: Bool {
    UserDefaults.standard.bool(forKey: "CalmLightHDRReference")
  }

  var body: some View {
    GeometryReader { proxy in
      Rectangle()
        .fill(.black)
        .colorEffect(
          ShaderLibrary.candleFlame(
            .float2(proxy.size),
            .float(1_900),
            .float(1),
            .float2(0, 0),
            .float(1_000),
            .color(Color(Color.Resolved(colorSpace: .sRGBLinear, red: 1, green: 1, blue: 1)))
          )
        )
        .drawingGroup(opaque: true, colorMode: .extendedLinear)
    }
    .frame(width: 140, height: 140)
    .overlay(alignment: .bottom) {
      Text("SDR 1.0")
        .font(.caption.monospaced())
        .foregroundStyle(.black)
        .padding(4)
    }
  }
}
#endif
