//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import SwiftUI

/// A Farg-owned display-referred chart for comparing LUT color responses.
///
/// The artwork intentionally uses ordinary SwiftUI views instead of `Canvas`
/// or hand-authored pixel coordinates. Its output is sRGB reference imagery,
/// not camera Log data or a color-calibration target.
struct TechnicalColorChartView: View {

  var body: some View {
    VStack(spacing: 4) {
      TechnicalColorChartHeader()
        .frame(height: 16)

      TechnicalColorChartNeutralScale()
        .frame(height: 24)

      TechnicalColorChartPatchGrid()
        .frame(height: 72)

      TechnicalColorChartGradientStrip()
        .frame(height: 44)
    }
    .padding(6)
    .frame(
      width: TechnicalColorChartRenderer.outputSize.width,
      height: TechnicalColorChartRenderer.outputSize.height
    )
    .background(TechnicalChartRGB.background.color)
  }
}

/// Rasterizes the exact SwiftUI chart used for visual design and previews.
@MainActor
enum TechnicalColorChartRenderer {

  /// The bounded raster size shared by Settings thumbnails and LUT cells.
  static let outputSize = CGSize(
    width: CGFloat(LUTPreviewSourceImage.maximumPixelSize),
    height: 188
  )

  /// A failure to obtain the raster representation from SwiftUI.
  enum RenderingError: LocalizedError {
    case unavailable

    var errorDescription: String? {
      switch self {
      case .unavailable:
        "Färg couldn't create its built-in technical color chart."
      }
    }
  }

  /// Produces an opaque sRGB raster from `TechnicalColorChartView`.
  static func makeImage() throws -> CGImage {
    let renderer = ImageRenderer(content: TechnicalColorChartView())
    renderer.proposedSize = ProposedViewSize(
      width: outputSize.width,
      height: outputSize.height
    )
    renderer.scale = 1
    renderer.isOpaque = true
    renderer.colorMode = .nonLinear
    renderer.allowedDynamicRange = .standard

    guard let image = renderer.cgImage else {
      throw RenderingError.unavailable
    }
    return image
  }
}

/// Identifies the chart and its embedded display profile at thumbnail scale.
private struct TechnicalColorChartHeader: View {

  var body: some View {
    HStack(spacing: 5) {
      HStack(spacing: 1) {
        ForEach(TechnicalChartRGB.headerMarks) { patch in
          Rectangle()
            .fill(patch.color)
        }
      }
      .frame(width: 30, height: 6)

      Text(verbatim: "FARG")
        .font(.system(size: 8, weight: .black, design: .rounded))
        .foregroundStyle(.white)

      Text(verbatim: "TECHNICAL COLOR CHART")
        .font(.system(size: 6, weight: .semibold, design: .monospaced))
        .foregroundStyle(.white.opacity(0.68))

      Spacer(minLength: 4)

      Text(verbatim: "sRGB")
        .font(.system(size: 6, weight: .bold, design: .monospaced))
        .foregroundStyle(.black)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(Rectangle().fill(.white.opacity(0.86)))
    }
  }
}

/// Exposes black level, neutral separation, and highlight clipping.
private struct TechnicalColorChartNeutralScale: View {

  var body: some View {
    HStack(spacing: 2) {
      ForEach(TechnicalChartRGB.neutralScale) { patch in
        Rectangle()
          .fill(patch.color)
      }
    }
  }
}

/// Exposes hue rotations, saturation changes, and natural-color separation.
private struct TechnicalColorChartPatchGrid: View {

  var body: some View {
    Grid(horizontalSpacing: 2, verticalSpacing: 2) {
      ForEach(TechnicalChartPatchRow.rows) { row in
        GridRow {
          ForEach(row.patches) { patch in
            Rectangle()
              .fill(patch.color)
          }
        }
      }
    }
  }
}

/// Combines continuous ramps with discrete skin-tone reference patches.
private struct TechnicalColorChartGradientStrip: View {

  var body: some View {
    HStack(spacing: 4) {
      VStack(spacing: 2) {
        Rectangle()
          .fill(
            LinearGradient(
              colors: TechnicalChartRGB.luminanceGradient.map(\.color),
              startPoint: .leading,
              endPoint: .trailing
            )
          )

        Rectangle()
          .fill(
            LinearGradient(
              colors: TechnicalChartRGB.hueGradient.map(\.color),
              startPoint: .leading,
              endPoint: .trailing
            )
          )
      }

      HStack(spacing: 2) {
        ForEach(TechnicalChartRGB.skinTones) { patch in
          Rectangle()
            .fill(patch.color)
        }
      }
      .frame(width: 88)
    }
  }
}

/// One explicit sRGB color used by the chart's SwiftUI primitives.
private struct TechnicalChartRGB: Identifiable, Hashable {

  let id: String
  let red: Double
  let green: Double
  let blue: Double

  var color: Color {
    Color(
      .sRGB,
      red: red,
      green: green,
      blue: blue,
      opacity: 1
    )
  }

  static let background = Self(
    id: "background",
    red: 0.018,
    green: 0.020,
    blue: 0.024
  )

  static let headerMarks: [Self] = [
    Self(id: "header-red", red: 0.94, green: 0.10, blue: 0.08),
    Self(id: "header-green", red: 0.08, green: 0.75, blue: 0.24),
    Self(id: "header-blue", red: 0.08, green: 0.32, blue: 0.96),
  ]

  static let neutralScale: [Self] = [
    gray(id: "neutral-00", 0.00),
    gray(id: "neutral-02", 0.02),
    gray(id: "neutral-05", 0.05),
    gray(id: "neutral-10", 0.10),
    gray(id: "neutral-18", 0.18),
    gray(id: "neutral-28", 0.28),
    gray(id: "neutral-40", 0.40),
    gray(id: "neutral-55", 0.55),
    gray(id: "neutral-70", 0.70),
    gray(id: "neutral-84", 0.84),
    gray(id: "neutral-94", 0.94),
    gray(id: "neutral-100", 1.00),
  ]

  static let luminanceGradient: [Self] = [
    gray(id: "gradient-black", 0),
    gray(id: "gradient-middle", 0.5),
    gray(id: "gradient-white", 1),
  ]

  static let hueGradient: [Self] = [
    Self(id: "gradient-red-a", red: 1, green: 0, blue: 0),
    Self(id: "gradient-yellow", red: 1, green: 1, blue: 0),
    Self(id: "gradient-green", red: 0, green: 1, blue: 0),
    Self(id: "gradient-cyan", red: 0, green: 1, blue: 1),
    Self(id: "gradient-blue", red: 0, green: 0, blue: 1),
    Self(id: "gradient-magenta", red: 1, green: 0, blue: 1),
    Self(id: "gradient-red-b", red: 1, green: 0, blue: 0),
  ]

  static let skinTones: [Self] = [
    Self(id: "skin-deep", red: 0.21, green: 0.10, blue: 0.07),
    Self(id: "skin-medium", red: 0.47, green: 0.25, blue: 0.17),
    Self(id: "skin-light", red: 0.76, green: 0.50, blue: 0.37),
    Self(id: "skin-pale", red: 0.93, green: 0.75, blue: 0.63),
  ]

  private static func gray(id: String, _ level: Double) -> Self {
    Self(id: id, red: level, green: level, blue: level)
  }
}

/// One stable row of color patches in the chart's central grid.
private struct TechnicalChartPatchRow: Identifiable {

  let id: String
  let patches: [TechnicalChartRGB]

  static let rows: [Self] = [
    Self(
      id: "saturated",
      patches: [
        TechnicalChartRGB(id: "red", red: 0.90, green: 0.07, blue: 0.06),
        TechnicalChartRGB(id: "orange", red: 0.95, green: 0.37, blue: 0.05),
        TechnicalChartRGB(id: "yellow", red: 0.95, green: 0.82, blue: 0.06),
        TechnicalChartRGB(id: "green", red: 0.08, green: 0.66, blue: 0.18),
        TechnicalChartRGB(id: "cyan", red: 0.04, green: 0.65, blue: 0.73),
        TechnicalChartRGB(id: "blue", red: 0.05, green: 0.22, blue: 0.82),
        TechnicalChartRGB(id: "violet", red: 0.42, green: 0.13, blue: 0.73),
        TechnicalChartRGB(id: "magenta", red: 0.79, green: 0.10, blue: 0.50),
      ]
    ),
    Self(
      id: "natural",
      patches: [
        TechnicalChartRGB(id: "brick", red: 0.50, green: 0.16, blue: 0.10),
        TechnicalChartRGB(id: "sand", red: 0.75, green: 0.58, blue: 0.34),
        TechnicalChartRGB(id: "foliage", red: 0.21, green: 0.41, blue: 0.13),
        TechnicalChartRGB(id: "mint", red: 0.38, green: 0.72, blue: 0.55),
        TechnicalChartRGB(id: "sky", red: 0.27, green: 0.55, blue: 0.79),
        TechnicalChartRGB(id: "navy", red: 0.08, green: 0.16, blue: 0.34),
        TechnicalChartRGB(id: "lavender", red: 0.57, green: 0.42, blue: 0.72),
        TechnicalChartRGB(id: "rose", red: 0.74, green: 0.34, blue: 0.43),
      ]
    ),
  ]
}

#Preview("Technical Color Chart") {
  TechnicalColorChartView()
    .padding()
    .background(.gray)
}
