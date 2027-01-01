//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// One row-major 3×3 matrix used for linear-light gamut conversion.
///
/// Values intentionally remain extended-range: camera primaries can produce
/// negative Display-P3 channels that must survive the later DWG conversion.
nonisolated struct CameraLogMatrix3x3: Sendable {
  let row0: SIMD3<Double>
  let row1: SIMD3<Double>
  let row2: SIMD3<Double>

  /// Multiplies this matrix by one RGB column vector.
  func applying(to value: SIMD3<Double>) -> SIMD3<Double> {
    SIMD3(
      dot(row0, value),
      dot(row1, value),
      dot(row2, value)
    )
  }

  /// Returns the inverse gamut transform when this matrix is nonsingular.
  func inverted() -> Self? {
    let a = row0.x
    let b = row0.y
    let c = row0.z
    let d = row1.x
    let e = row1.y
    let f = row1.z
    let g = row2.x
    let h = row2.y
    let i = row2.z
    let determinant =
      a * (e * i - f * h)
      - b * (d * i - f * g)
      + c * (d * h - e * g)
    guard abs(determinant) > 1e-12 else { return nil }
    return Self(
      row0: SIMD3(
        (e * i - f * h) / determinant,
        (c * h - b * i) / determinant,
        (b * f - c * e) / determinant
      ),
      row1: SIMD3(
        (f * g - d * i) / determinant,
        (a * i - c * g) / determinant,
        (c * d - a * f) / determinant
      ),
      row2: SIMD3(
        (d * h - e * g) / determinant,
        (b * g - a * h) / determinant,
        (a * e - b * d) / determinant
      )
    )
  }

  private func dot(
    _ lhs: SIMD3<Double>,
    _ rhs: SIMD3<Double>
  ) -> Double {
    lhs.x * rhs.x + lhs.y * rhs.y + lhs.z * rhs.z
  }
}

/// Coefficients for the inverse of a linear-to-log piecewise transfer.
///
/// The logarithmic branch is `(base^((v - d) / c) - b) / a`; the toe branch
/// is `(v - f) / e`. This single published form covers ARRI LogC3, Leica,
/// Insta360, Sony S-Log3, Panasonic, Fujifilm, DJI, RED, and related profiles.
nonisolated struct PiecewiseLogTransferParameters: Sendable {
  let encodedCut: Double
  let a: Double
  let b: Double
  let c: Double
  let d: Double
  let e: Double
  let f: Double

  /// Whether an encoded value exactly on `encodedCut` uses the Log branch.
  let logBranchIncludesCut: Bool

  init(
    encodedCut: Double,
    a: Double,
    b: Double,
    c: Double,
    d: Double,
    e: Double,
    f: Double,
    logBranchIncludesCut: Bool = true
  ) {
    self.encodedCut = encodedCut
    self.a = a
    self.b = b
    self.c = c
    self.d = d
    self.e = e
    self.f = f
    self.logBranchIncludesCut = logBranchIncludesCut
  }
}

/// Manufacturer-published inverse transfer evaluated before gamut conversion.
nonisolated enum CameraLogTransferFunction: Sendable {
  /// Base-10 logarithmic branch plus a linear toe.
  case piecewiseLog10(PiecewiseLogTransferParameters)

  /// Natural-logarithmic branch plus a linear toe.
  case piecewiseNaturalLog(PiecewiseLogTransferParameters)

  /// Apple Log Profile v1/v2 transfer.
  case appleLog

  /// Exposure-index-independent ARRI LogC4 curve.
  case arriLogC4

  /// Symmetric signed logarithm used by Canon Log and Canon Log 2.
  case canonSignedLog(slope: Double, multiplier: Double, offset: Double)

  /// Three-branch Canon Log 3 curve.
  case canonLog3

  /// Nikon's 10-bit code-domain N-Log curve.
  case nikonNLog

  /// GoPro GP-Log2 with its published +1.8 EV scene-reflection normalization.
  case goProGPLog2

  /// Stable selector mirrored by `InputColorTransformKernels.metal`.
  var kernelCode: Float {
    switch self {
    case .piecewiseLog10: 1
    case .piecewiseNaturalLog: 2
    case .appleLog: 3
    case .arriLogC4: 4
    case .canonSignedLog: 5
    case .canonLog3: 6
    case .nikonNLog: 7
    case .goProGPLog2: 8
    }
  }

  /// First four numeric arguments consumed by the generic Metal decoder.
  var kernelParameters0: SIMD4<Double> {
    switch self {
    case .piecewiseLog10(let p), .piecewiseNaturalLog(let p):
      SIMD4(p.encodedCut, p.a, p.b, p.c)
    case .canonSignedLog(let slope, let multiplier, let offset):
      SIMD4(slope, multiplier, offset, 0)
    default:
      .zero
    }
  }

  /// Remaining numeric arguments consumed by the generic Metal decoder.
  var kernelParameters1: SIMD4<Double> {
    switch self {
    case .piecewiseLog10(let p), .piecewiseNaturalLog(let p):
      SIMD4(p.d, p.e, p.f, p.logBranchIncludesCut ? 1 : 0)
    default:
      .zero
    }
  }

  /// Reconstructs relative scene-linear reflection from one normalized value.
  func decode(_ encoded: Double) -> Double {
    switch self {
    case .piecewiseLog10(let p):
      if encoded < p.encodedCut
        || (encoded == p.encodedCut && !p.logBranchIncludesCut)
      {
        return (encoded - p.f) / p.e
      }
      return (pow(10, (encoded - p.d) / p.c) - p.b) / p.a

    case .piecewiseNaturalLog(let p):
      if encoded < p.encodedCut
        || (encoded == p.encodedCut && !p.logBranchIncludesCut)
      {
        return (encoded - p.f) / p.e
      }
      return (exp((encoded - p.d) / p.c) - p.b) / p.a

    case .appleLog:
      let linearFloor = -0.05641088
      let transition = 0.20855531595464202
      if encoded < 0 {
        return linearFloor
      }
      if encoded < transition {
        return sqrt(encoded / 47.28711236) + linearFloor
      }
      return exp2((encoded - 0.69336945) / 0.08550479) - 0.00964052

    case .arriLogC4:
      let a = (pow(2.0, 18.0) - 16) / 117.45
      let b = (1023.0 - 95) / 1023
      let c = 95.0 / 1023
      let s = (7 * log(2.0) * pow(2.0, 7 - 14 * c / b)) / (a * b)
      let t = (pow(2.0, 14 * (-c / b) + 6) - 64) / a
      if encoded < 0 {
        return encoded * s + t
      }
      return (pow(2.0, 14 * (encoded - c) / b + 6) - 64) / a

    case .canonSignedLog(let slope, let multiplier, let offset):
      let canonLinear: Double
      if encoded < offset {
        canonLinear =
          -(pow(10, (offset - encoded) / slope) - 1) / multiplier
      } else {
        canonLinear =
          (pow(10, (encoded - offset) / slope) - 1) / multiplier
      }
      return canonLinear * 0.9

    case .canonLog3:
      let canonLinear: Double
      if encoded < 0.097465473 {
        canonLinear =
          (1 - pow(10, (0.12783901 - encoded) / 0.36726845))
          / 14.98325
      } else if encoded <= 0.15277891 {
        canonLinear = (encoded - 0.12512219) / 1.9754798
      } else {
        canonLinear =
          (pow(10, (encoded - 0.12240537) / 0.36726845) - 1)
          / 14.98325
      }
      return canonLinear * 0.9

    case .nikonNLog:
      let codeValue = encoded * 1023
      if codeValue < 452 {
        let base = codeValue / 650
        return base * base * base - 0.0075
      }
      return exp((codeValue - 619) / 150)

    case .goProGPLog2:
      let sensorLinear = (pow(600, encoded) - 1) / 599
      return sensorLinear * exp2(1.8)
    }
  }

  /// Encodes relative scene-linear reflection into this camera Log curve.
  ///
  /// This is the analytic inverse of `decode(_:)`. It is used after Farg's
  /// linear-light adjustments when a Base LUT explicitly expects the camera's
  /// original Log transfer function.
  func encode(_ linear: Double) -> Double {
    switch self {
    case .piecewiseLog10(let p):
      let linearCut = (p.encodedCut - p.f) / p.e
      if linear < linearCut
        || (linear == linearCut && !p.logBranchIncludesCut)
      {
        return p.e * linear + p.f
      }
      return p.c * log10(p.a * linear + p.b) + p.d

    case .piecewiseNaturalLog(let p):
      let linearCut = (p.encodedCut - p.f) / p.e
      if linear < linearCut
        || (linear == linearCut && !p.logBranchIncludesCut)
      {
        return p.e * linear + p.f
      }
      return p.c * log(p.a * linear + p.b) + p.d

    case .appleLog:
      let linearFloor = -0.05641088
      let transition = 0.20855531595464202
      let linearTransition =
        sqrt(transition / 47.28711236) + linearFloor
      if linear <= linearFloor {
        return 0
      }
      if linear < linearTransition {
        let delta = linear - linearFloor
        return 47.28711236 * delta * delta
      }
      return 0.08550479 * log2(linear + 0.00964052) + 0.69336945

    case .arriLogC4:
      let a = (pow(2.0, 18.0) - 16) / 117.45
      let b = (1023.0 - 95) / 1023
      let c = 95.0 / 1023
      let s = (7 * log(2.0) * pow(2.0, 7 - 14 * c / b)) / (a * b)
      let t = (pow(2.0, 14 * (-c / b) + 6) - 64) / a
      if linear < t {
        return (linear - t) / s
      }
      return ((log2(a * linear + 64) - 6) / 14) * b + c

    case .canonSignedLog(let slope, let multiplier, let offset):
      let canonLinear = linear / 0.9
      if canonLinear < 0 {
        return offset - slope * log10(1 - multiplier * canonLinear)
      }
      return offset + slope * log10(1 + multiplier * canonLinear)

    case .canonLog3:
      let canonLinear = linear / 0.9
      if canonLinear < -0.014 {
        return 0.12783901
          - 0.36726845 * log10(1 - 14.98325 * canonLinear)
      }
      if canonLinear <= 0.014 {
        return 1.9754798 * canonLinear + 0.12512219
      }
      return 0.36726845 * log10(1 + 14.98325 * canonLinear)
        + 0.12240537

    case .nikonNLog:
      let transition = pow(452.0 / 650.0, 3) - 0.0075
      if linear < transition {
        return 650 * cbrt(linear + 0.0075) / 1023
      }
      return (150 * log(linear) + 619) / 1023

    case .goProGPLog2:
      let sensorLinear = linear / exp2(1.8)
      return log(max(599 * sensorLinear + 1, Double.leastNonzeroMagnitude))
        / log(600)
    }
  }
}

/// Complete analytic contract for one camera transfer-and-gamut pairing.
///
/// The manufacturer documents that normatively define these constants are
/// tracked with the supported and excluded catalog in `docs/SPECIFICATION.md`.
package nonisolated struct CameraLogSpecification: Sendable {
  let transfer: CameraLogTransferFunction
  let linearSourceToDisplayP3: CameraLogMatrix3x3

  /// Converts Farg's linear Display-P3 working values back to source primaries.
  var linearDisplayP3ToSource: CameraLogMatrix3x3 {
    guard let inverse = linearSourceToDisplayP3.inverted() else {
      preconditionFailure("Camera gamut transform must be invertible.")
    }
    return inverse
  }
}

extension ColorSpaceDescriptor {

  /// Complete analytic definition selected by this color-space descriptor.
  package nonisolated var cameraLogSpecification: CameraLogSpecification? {
    guard let transfer, let sourceGamut else { return nil }
    return CameraLogSpecification(
      transfer: transfer,
      linearSourceToDisplayP3: sourceGamut.linearToDisplayP3
    )
  }

  private nonisolated var transfer: CameraLogTransferFunction? {
    switch self {
    case .Apple.appleLogBT2020, .Apple.appleLog2WideGamut:
      .appleLog
    case .ARRI.logC3EI160WideGamut3:
      .piecewiseLog10(Self.logC3(0.005561, 0.080216, 0.269036, 0.381991, 5.842037, 0.092778))
    case .ARRI.logC3EI200WideGamut3:
      .piecewiseLog10(Self.logC3(0.006208, 0.076621, 0.266007, 0.382478, 5.776265, 0.092782))
    case .ARRI.logC3EI250WideGamut3:
      .piecewiseLog10(Self.logC3(0.006871, 0.072941, 0.262978, 0.382966, 5.710494, 0.092786))
    case .ARRI.logC3EI320WideGamut3:
      .piecewiseLog10(Self.logC3(0.007622, 0.068768, 0.259627, 0.383508, 5.637732, 0.092791))
    case .ARRI.logC3EI400WideGamut3:
      .piecewiseLog10(Self.logC3(0.008318, 0.064901, 0.256598, 0.383999, 5.571960, 0.092795))
    case .ARRI.logC3EI500WideGamut3:
      .piecewiseLog10(Self.logC3(0.009031, 0.060939, 0.253569, 0.384493, 5.506188, 0.092800))
    case .ARRI.logC3EI640WideGamut3:
      .piecewiseLog10(Self.logC3(0.009840, 0.056443, 0.250219, 0.385040, 5.433426, 0.092805))
    case .ARRI.logC3EI800WideGamut3:
      .piecewiseLog10(Self.logC3(0.010591, 0.052272, 0.247190, 0.385537, 5.367655, 0.092809))
    case .ARRI.logC3EI1000WideGamut3:
      .piecewiseLog10(Self.logC3(0.011361, 0.047996, 0.244161, 0.386036, 5.301883, 0.092814))
    case .ARRI.logC3EI1280WideGamut3:
      .piecewiseLog10(Self.logC3(0.012235, 0.043137, 0.240810, 0.386590, 5.229121, 0.092819))
    case .ARRI.logC3EI1600WideGamut3:
      .piecewiseLog10(Self.logC3(0.013047, 0.038625, 0.237781, 0.387093, 5.163350, 0.092824))
    case .ARRI.logC4WideGamut4:
      .arriLogC4
    case .BlackmagicDesign.filmGen5WideGamutGen45:
      .piecewiseNaturalLog(
        .init(
          encodedCut: 0.13388378308667,
          a: 1,
          b: 0.005494072432257808,
          c: 0.08692876065491224,
          d: 0.5300133392291939,
          e: 8.283605932402494,
          f: 0.09246575342465753
        )
      )
    case .Canon.canonLogBT709, .Canon.canonLogCinemaGamut:
      .canonSignedLog(
        slope: 0.45310179,
        multiplier: 10.1596,
        offset: 0.12512248
      )
    case .Canon.canonLog2BT709, .Canon.canonLog2BT2020,
      .Canon.canonLog2CinemaGamut:
      .canonSignedLog(
        slope: 0.24136077,
        multiplier: 87.099375,
        offset: 0.092864125
      )
    case .Canon.canonLog3BT709, .Canon.canonLog3BT2020,
      .Canon.canonLog3CinemaGamut:
      .canonLog3
    case .DJI.dLogDGamutZenmuseX9:
      .piecewiseLog10(
        .init(
          encodedCut: 0.14,
          a: 0.9892,
          b: 0.0108,
          c: 1 / 3.89616,
          d: 2.27752 / 3.89616,
          e: 6.025,
          f: 0.0929,
          logBranchIncludesCut: false
        )
      )
    case .Fujifilm.fLogFGamut:
      .piecewiseLog10(
        .init(
          encodedCut: 0.100537775223865,
          a: 0.555556,
          b: 0.009468,
          c: 0.344676,
          d: 0.790453,
          e: 8.735631,
          f: 0.092864
        )
      )
    case .Fujifilm.fLog2FGamut, .Fujifilm.fLog2CFGamutC:
      .piecewiseLog10(
        .init(
          encodedCut: 0.100686685370811,
          a: 5.555556,
          b: 0.064829,
          c: 0.245281,
          d: 0.384316,
          e: 8.799461,
          f: 0.092864
        )
      )
    case .GoPro.gpLog2BT2020:
      .goProGPLog2
    case .Insta360.iLog10BitBT2020:
      .piecewiseLog10(
        .init(
          encodedCut: 0.154402,
          a: 1,
          b: 0.01,
          c: 0.280055,
          d: 0.623992,
          e: 5.77837328,
          f: 0.09055934
        )
      )
    case .Leica.lLogBT2020:
      .piecewiseLog10(
        .init(
          encodedCut: 0.138,
          a: 1.3,
          b: 0.0115,
          c: 0.27,
          d: 0.6,
          e: 8,
          f: 0.09,
          logBranchIncludesCut: false
        )
      )
    case .Nikon.nLogBT2020:
      .nikonNLog
    case .Panasonic.vLogVGamut:
      .piecewiseLog10(
        .init(
          encodedCut: 0.181,
          a: 1,
          b: 0.00873,
          c: 0.241514,
          d: 0.598206,
          e: 5.6,
          f: 0.125
        )
      )
    case .RED.log3G10WideGamutRGB:
      .piecewiseLog10(
        .init(
          encodedCut: 0,
          a: 155.975327,
          b: 1 + 155.975327 * 0.01,
          c: 0.224282,
          d: 0,
          e: 15.1927,
          f: 15.1927 * 0.01
        )
      )
    case .Sony.sLog3SGamut3, .Sony.sLog3SGamut3Cine:
      .piecewiseLog10(Self.sonySLog3())
    default:
      nil
    }
  }

  private nonisolated static func logC3(
    _ linearCut: Double,
    _ b: Double,
    _ c: Double,
    _ d: Double,
    _ e: Double,
    _ f: Double
  ) -> PiecewiseLogTransferParameters {
    .init(
      encodedCut: e * linearCut + f,
      a: 5.555556,
      b: b,
      c: c,
      d: d,
      e: e,
      f: f,
      logBranchIncludesCut: false
    )
  }

  private nonisolated static func sonySLog3() -> PiecewiseLogTransferParameters {
    let encodedCut = 171.2102946929 / 1023.0
    let scale = 1.0 / 0.19
    let offset = 0.01 / 0.19
    let logSlope = 261.5 / 1023.0
    let gray = 420.0 / 1023.0
    let toeSlope = (171.2102946929 - 95.0) / (1023.0 * 0.01125)
    let black = 95.0 / 1023.0
    return .init(
      encodedCut: encodedCut,
      a: scale,
      b: offset,
      c: logSlope,
      d: gray,
      e: toeSlope,
      f: black
    )
  }
}

extension ColorSpaceDescriptor {

  private nonisolated var sourceGamut: CameraLogSourceGamut? {
    switch self {
    case .Apple.appleLogBT2020, .Canon.canonLog2BT2020,
      .Canon.canonLog3BT2020, .Fujifilm.fLogFGamut,
      .Fujifilm.fLog2FGamut, .GoPro.gpLog2BT2020,
      .Insta360.iLog10BitBT2020, .Leica.lLogBT2020,
      .Nikon.nLogBT2020:
      .bt2020
    case .Apple.appleLog2WideGamut:
      .appleWideGamut
    case .ARRI.logC3EI160WideGamut3, .ARRI.logC3EI200WideGamut3,
      .ARRI.logC3EI250WideGamut3, .ARRI.logC3EI320WideGamut3,
      .ARRI.logC3EI400WideGamut3, .ARRI.logC3EI500WideGamut3,
      .ARRI.logC3EI640WideGamut3, .ARRI.logC3EI800WideGamut3,
      .ARRI.logC3EI1000WideGamut3, .ARRI.logC3EI1280WideGamut3,
      .ARRI.logC3EI1600WideGamut3:
      .arriWideGamut3
    case .ARRI.logC4WideGamut4:
      .arriWideGamut4
    case .BlackmagicDesign.filmGen5WideGamutGen45:
      .blackmagicWideGamut
    case .Canon.canonLogBT709, .Canon.canonLog2BT709,
      .Canon.canonLog3BT709:
      .bt709
    case .Canon.canonLogCinemaGamut, .Canon.canonLog2CinemaGamut,
      .Canon.canonLog3CinemaGamut:
      .canonCinemaGamut
    case .DJI.dLogDGamutZenmuseX9:
      .djiDGamut
    case .Fujifilm.fLog2CFGamutC:
      .fujifilmFGamutC
    case .Panasonic.vLogVGamut:
      .panasonicVGamut
    case .RED.log3G10WideGamutRGB:
      .redWideGamutRGB
    case .Sony.sLog3SGamut3:
      .sonySGamut3
    case .Sony.sLog3SGamut3Cine:
      .sonySGamut3Cine
    default:
      nil
    }
  }
}

/// Source gamuts whose numeric primaries or RGB-to-XYZ matrices are published.
private nonisolated enum CameraLogSourceGamut {
  case bt709
  case bt2020
  case appleWideGamut
  case arriWideGamut3
  case arriWideGamut4
  case blackmagicWideGamut
  case canonCinemaGamut
  case djiDGamut
  case fujifilmFGamutC
  case panasonicVGamut
  case redWideGamutRGB
  case sonySGamut3
  case sonySGamut3Cine

  /// Converts this source's scene-linear RGB directly to linear Display-P3.
  var linearToDisplayP3: CameraLogMatrix3x3 {
    switch self {
    case .bt709:
      .init(
        row0: SIMD3(0.822461968714362, 0.177538031285638, 0),
        row1: SIMD3(0.033194198850961, 0.966805801149038, 0),
        row2: SIMD3(0.017082630721120, 0.072397440663963, 0.910519928614916)
      )
    case .bt2020:
      .init(
        row0: SIMD3(1.343578252584332, -0.282179670526136, -0.061398582058196),
        row1: SIMD3(-0.065297452789120, 1.075787915848573, -0.010490463059455),
        row2: SIMD3(0.002821787261701, -0.019598494524494, 1.016776707262793)
      )
    case .appleWideGamut:
      .init(
        row0: SIMD3(1.381979018403, -0.193471576976, -0.188507441428),
        row1: SIMD3(-0.064189310208, 1.253794751070, -0.189605440861),
        row2: SIMD3(-0.019606442775, -0.087792531131, 1.107398973906)
      )
    case .arriWideGamut3:
      .init(
        row0: SIMD3(1.317823020233072, -0.204952935463768, -0.112870003244557),
        row1: SIMD3(-0.014537673554873, 1.272476665205249, -0.257939046271991),
        row2: SIMD3(0.003308455623988, -0.119201491392643, 1.115893276877563)
      )
    case .arriWideGamut4:
      .init(
        row0: SIMD3(1.520502397024585, -0.404298662716381, -0.116203734308204),
        row1: SIMD3(-0.136031583651992, 1.269847979859559, -0.133816396207568),
        row2: SIMD3(0.005878517056061, -0.054875660547382, 1.048997143491320)
      )
    case .blackmagicWideGamut:
      .init(
        row0: SIMD3(1.274636728533102, -0.191126160414163, -0.083507055277646),
        row1: SIMD3(-0.031430923848087, 1.282952843144372, -0.251495530019547),
        row2: SIMD3(-0.026844385165625, -0.138407127644023, 1.165011134800175)
      )
    case .canonCinemaGamut:
      .init(
        row0: SIMD3(1.546029803198196, -0.391371391202593, -0.154658411995603),
        row1: SIMD3(-0.133667878860606, 1.419729136867214, -0.286061258006609),
        row2: SIMD3(-0.003492654036298, -0.287879725938305, 1.291372379974603)
      )
    case .djiDGamut:
      .init(
        row0: SIMD3(1.360072741804768, -0.240157219908895, -0.119951176815806),
        row1: SIMD3(-0.039273152750628, 1.270511979893884, -0.231198525551522),
        row2: SIMD3(-0.015832505788175, -0.134602088282917, 1.150185951606313)
      )
    case .fujifilmFGamutC:
      .init(
        row0: SIMD3(1.702603836387427, -0.641065816357763, -0.061538020029664),
        row1: SIMD3(-0.152323269367391, 1.291177865378662, -0.138854596011272),
        row2: SIMD3(0.006582551735206, -0.055797417778031, 1.049214866042824)
      )
    case .panasonicVGamut:
      .init(
        row0: SIMD3(1.455640782801889, -0.340328616622418, -0.115314578151636),
        row1: SIMD3(-0.104475303825747, 1.239511501759284, -0.135035423066183),
        row2: SIMD3(-0.004403266937034, -0.057982549166957, 1.062386021367068)
      )
    case .redWideGamutRGB:
      .init(
        row0: SIMD3(1.598472244987843, -0.474181729214990, -0.124292525034234),
        row1: SIMD3(-0.106439730578051, 1.420772508936051, -0.314332027115331),
        row2: SIMD3(-0.071727139893770, -0.394119519187991, 1.465845907460315)
      )
    case .sonySGamut3:
      .init(
        row0: SIMD3(1.513123810207511, -0.413319789960851, -0.099804020246660),
        row1: SIMD3(-0.108602127015999, 1.279792475046487, -0.171190348030489),
        row2: SIMD3(-0.004577290037461, -0.050899004503795, 1.055476294541257)
      )
    case .sonySGamut3Cine:
      .init(
        row0: SIMD3(1.306409074362619, -0.192504965315915, -0.113904109046703),
        row1: SIMD3(-0.118584631371237, 1.352944048292613, -0.234359416921376),
        row2: SIMD3(-0.025591493745001, -0.084960726649850, 1.110552220394850)
      )
    }
  }
}
