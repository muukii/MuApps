//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import Foundation

/// The stable identity of one tone curve point inside ``IdentifiedToneCurves``.
///
/// Brightroom's `ToneCurve` addresses points by index, and an index changes
/// when a neighbor is inserted or removed. The editor needs an identity that
/// follows a point through those edits: the selection, a drag, accessibility
/// identifiers, and the link between corresponding points in Y, R, G, and B.
enum ToneCurvePointID: Hashable, Sendable {

  /// The first point of a curve, which cannot be removed.
  case blackEndpoint

  /// The last point of a curve, which cannot be removed.
  case whiteEndpoint

  /// A removable point between the endpoints.
  case interior(UUID)

  /// Whether this identity names one of the two non-removable endpoints.
  var isEndpoint: Bool {
    switch self {
    case .blackEndpoint, .whiteEndpoint:
      true
    case .interior:
      false
    }
  }
}

/// Four YRGB tone curves with a stable identity for every point.
///
/// ToneCurveUI edits this value rather than bare `ToneCurveFeature.Curves`.
/// Each channel keeps one ``ToneCurvePointID`` per point, aligned with that
/// curve's `points`, and every edit changes a curve and its identities
/// together. Points that share an identity in several channels are one
/// logical point, which linked editing moves and removes together.
///
/// The identities are editor state. They live beside the curves rather than
/// in the editor view, so links survive the editor leaving and re-entering
/// the hierarchy. Render ``curves``.
public struct IdentifiedToneCurves: Equatable, Sendable {

  /// One point and its identity, in the order of a curve's points.
  struct IdentifiedPoint: Identifiable, Equatable, Sendable {
    let id: ToneCurvePointID
    let point: ToneCurve.Point
  }

  /// Four neutral curves.
  public static let neutral = IdentifiedToneCurves()

  /// The authored curves, as Brightroom renders them.
  public private(set) var curves: ToneCurveFeature.Curves

  private var pointIDs: ChannelPointIDs

  /// Creates a value from curves without identities, such as curves the host
  /// stored or replaced.
  ///
  /// Endpoints receive the endpoint identities. Interior points that sit at
  /// the same input in several channels share one identity, the structure
  /// linked insertion creates, so they edit together again; every other
  /// interior point receives an identity of its own.
  public init(curves: ToneCurveFeature.Curves = .neutral) {
    var sharedInteriorIDs: [Double: UUID] = [:]
    var pointIDs = ChannelPointIDs()
    for channel in ToneCurveFeature.Channel.allCases {
      let points = curves[channel].points
      pointIDs[channel] = points.indices.map { index in
        if index == points.startIndex {
          return .blackEndpoint
        }
        if index == points.index(before: points.endIndex) {
          return .whiteEndpoint
        }
        let input = points[index].input
        if let shared = sharedInteriorIDs[input] {
          return .interior(shared)
        }
        let id = UUID()
        sharedInteriorIDs[input] = id
        return .interior(id)
      }
    }
    self.curves = curves
    self.pointIDs = pointIDs
  }

  /// The curve of one channel.
  public subscript(channel: ToneCurveFeature.Channel) -> ToneCurve {
    curves[channel]
  }

  /// The identities of one channel's points, in `points` order.
  func pointIDs(in channel: ToneCurveFeature.Channel) -> [ToneCurvePointID] {
    pointIDs[channel]
  }

  /// One channel's points paired with their identities.
  func identifiedPoints(in channel: ToneCurveFeature.Channel) -> [IdentifiedPoint] {
    zip(pointIDs[channel], curves[channel].points).map { id, point in
      IdentifiedPoint(id: id, point: point)
    }
  }

  /// The current index of a point in one channel's curve.
  func index(of id: ToneCurvePointID, in channel: ToneCurveFeature.Channel) -> Int? {
    pointIDs[channel].firstIndex(of: id)
  }

  /// The coordinates of a point in one channel, or `nil` when the channel
  /// has no point with that identity.
  func point(id: ToneCurvePointID, in channel: ToneCurveFeature.Channel) -> ToneCurve.Point? {
    index(of: id, in: channel).map { curves[channel].points[$0] }
  }

  /// Inserts an interior point with the given identity into one channel.
  ///
  /// The curve places and clamps the point.
  ///
  /// - Returns: `false`, leaving the value unchanged, when `id` is an endpoint
  ///   identity or already exists in the channel, or when the curve rejects
  ///   the insertion.
  @discardableResult
  mutating func insertPoint(
    id: ToneCurvePointID,
    input: Double,
    output: Double,
    in channel: ToneCurveFeature.Channel
  ) -> Bool {
    guard id.isEndpoint == false,
      index(of: id, in: channel) == nil,
      let index = curves[channel].insertPoint(input: input, output: output)
    else {
      return false
    }
    pointIDs[channel].insert(id, at: index)
    return true
  }

  /// Moves a point of one channel; the curve clamps the destination.
  ///
  /// A channel without a point of that identity is left unchanged.
  mutating func movePoint(
    id: ToneCurvePointID,
    input: Double,
    output: Double,
    in channel: ToneCurveFeature.Channel
  ) {
    guard let index = index(of: id, in: channel) else { return }
    curves[channel].movePoint(at: index, input: input, output: output)
  }

  /// Removes an interior point from one channel.
  ///
  /// - Returns: `false`, leaving the value unchanged, when the channel has no
  ///   point of that identity or the point is an endpoint.
  @discardableResult
  mutating func removePoint(
    id: ToneCurvePointID,
    in channel: ToneCurveFeature.Channel
  ) -> Bool {
    guard let index = index(of: id, in: channel),
      curves[channel].removePoint(at: index)
    else {
      return false
    }
    pointIDs[channel].remove(at: index)
    return true
  }

  /// Restores one channel to the neutral curve without changing the others.
  mutating func reset(channel: ToneCurveFeature.Channel) {
    curves.reset(channel: channel)
    pointIDs[channel] = ChannelPointIDs.neutral
  }

  /// Restores all four channels.
  mutating func resetAll() {
    self = .neutral
  }
}

/// One identity list per channel, mirroring `ToneCurveFeature.Curves`.
private struct ChannelPointIDs: Equatable, Sendable {

  static let neutral: [ToneCurvePointID] = [.blackEndpoint, .whiteEndpoint]

  var y = Self.neutral
  var red = Self.neutral
  var green = Self.neutral
  var blue = Self.neutral

  subscript(channel: ToneCurveFeature.Channel) -> [ToneCurvePointID] {
    get {
      switch channel {
      case .y:
        y
      case .red:
        red
      case .green:
        green
      case .blue:
        blue
      }
    }
    set {
      switch channel {
      case .y:
        y = newValue
      case .red:
        red = newValue
      case .green:
        green = newValue
      case .blue:
        blue = newValue
      }
    }
  }
}
