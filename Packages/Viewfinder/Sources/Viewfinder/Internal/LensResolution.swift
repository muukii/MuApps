import Foundation

/// Which position a request lands on and which lens an intent selects. The camera's setters and
/// the engine's start share these rules, so both sides agree before discovery and after it.
enum LensResolution {
  /// The requested position when the device has it. Otherwise `.unspecified` when the device has
  /// that (a Mac), else the first discovered position. An undiscovered device keeps the request.
  static func position(requested: CameraPosition, available: [CameraPosition]) -> CameraPosition {
    guard let first = available.first, !available.contains(requested) else { return requested }
    return available.contains(.unspecified) ? .unspecified : first
  }

  /// The lens a position starts on: the full-sensor wide camera, else the full-sensor lens nearest
  /// 1×, else the first lens there. `preferredID` wins when it sits at that position (the system
  /// default camera on a Mac).
  static func defaultLens(at position: CameraPosition, in lenses: [CameraLens], preferredID: CameraLens.ID? = nil) -> CameraLens? {
    let candidates = lenses.filter { $0.position == position }
    if let preferredID, let preferred = candidates.first(where: { $0.id == preferredID }) {
      return preferred
    }
    let fullSensor = candidates.filter { $0.crop == 1 }
    if let wide = fullSensor.first(where: { $0.kind == .wide }) {
      return wide
    }
    return fullSensor.min { abs(log($0.displayZoom)) < abs(log($1.displayZoom)) } ?? candidates.first
  }

  /// The lens an intent selects: the one it names when discovered, else the default lens at its
  /// position. `nil` before discovery.
  static func lens(for intent: DeviceIntent, in lenses: [CameraLens], preferredID: CameraLens.ID? = nil) -> CameraLens? {
    if let id = intent.lensID, let lens = lenses.first(where: { $0.id == id }) {
      return lens
    }
    let position = position(requested: intent.position, available: positions(of: lenses))
    return defaultLens(at: position, in: lenses, preferredID: preferredID)
  }

  /// Positions in lens order, without repeats.
  static func positions(of lenses: [CameraLens]) -> [CameraPosition] {
    var seen: Set<CameraPosition> = []
    return lenses.map(\.position).filter { seen.insert($0).inserted }
  }
}
