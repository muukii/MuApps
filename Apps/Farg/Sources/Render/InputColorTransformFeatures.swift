//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics
import CoreImage
import Foundation

/// Decodes one explicitly selected camera Log profile into Färg's
/// extended-linear Display-P3 working space.
///
/// The source `CIImage` must be created with color management disabled so the
/// kernel receives the original RGB code values. This feature owns both the
/// inverse transfer function and the source-gamut-to-Display-P3 matrix.
nonisolated struct CameraLogDecodeFeature: ImageEffectFeatureType {

  /// Stable identity for the source interpretation stage.
  let id = FeatureID(rawValue: "farg.lut-input.camera-log-decode")

  /// Source interpretation always participates when this feature is present.
  let isEnabled = true

  /// The camera encoding selected for this clip.
  let profile: LUTInputColorProfile

  init(profile: LUTInputColorProfile) {
    precondition(profile.hasAnalyticTransform)
    self.profile = profile
  }

  func apply(
    to image: CIImage,
    context: FeatureEvaluationContext
  ) throws -> CIImage {
    try InputColorTransformRenderer.decodeCameraLog(
      image,
      profile: profile
    )
  }
}

/// Converts adjusted linear Display-P3 pixels to DaVinci Wide Gamut /
/// Intermediate, evaluates one LUT, and blends its display-referred result over
/// the adjusted linear source.
///
/// Keeping the conversion and blend in one feature preserves Färg's LUT amount
/// contract: zero is the pre-LUT image and one is the full LUT result. The
/// nested `ColorCubeFeature` continues to own Färg's established Device-RGB
/// cube evaluation, while this wrapper reinterprets its numeric output using
/// Färg's Rec.709 mastering contract before blending.
nonisolated struct DaVinciIntermediateLUTFeature: ImageEffectFeatureType {

  /// Stable identity distinct from the nested LUT's own feature identity.
  let id: FeatureID

  /// Whether this combined input-conversion and LUT stage participates.
  let isEnabled: Bool

  /// User-authored LUT opacity in the closed range zero through one.
  let amount: Double

  /// The selected LUT materialized at full strength.
  let lut: ColorCubeFeature

  var childFeatures: [any Feature] { [lut] }

  init(lut: ColorCubeFeature, amount: Double) {
    self.id = FeatureID(
      rawValue: "farg.davinci-intermediate-lut.\(lut.identifier)"
    )
    self.isEnabled = lut.isEnabled
    self.amount = min(max(amount, 0), 1)
    self.lut = ColorCubeFeature(
      id: lut.id,
      isEnabled: lut.isEnabled,
      name: lut.name,
      identifier: lut.identifier,
      amount: 1,
      dimension: lut.dimension,
      cubeData: lut.cubeData
    )
  }

  func validate() throws {
    try lut.validate()
  }

  func apply(
    to image: CIImage,
    context: FeatureEvaluationContext
  ) throws -> CIImage {
    let encoded =
      try InputColorTransformRenderer
      .encodeDaVinciIntermediate(image)

    // Brightroom's established color-cube feature evaluates both its input and
    // output in Device RGB. Pre-matching from that same space preserves the raw
    // DWG/Intermediate lookup coordinates at the cube boundary.
    let cubeColorSpace = CGColorSpaceCreateDeviceRGB()
    guard
      let cubeInput = encoded.matchedToWorkingSpace(
        from: cubeColorSpace
      )
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    let deviceRGBResult = try lut.apply(to: cubeInput, context: context)

    // The LUT's numeric output is authored as display-referred Rec.709, not
    // Device RGB. Recover those numbers from Brightroom's assumed cube space,
    // then interpret them with Färg's explicit mastering color space before
    // the result participates in the working-space amount blend.
    guard
      let numericLUTResult = deviceRGBResult.matchedFromWorkingSpace(
        to: cubeColorSpace
      ),
      let graded = numericLUTResult.matchedToWorkingSpace(
        from: FargLUTOutputColorSpace.rec709.lutResultColorSpace
      )
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    return try Self.blend(
      foreground: graded,
      background: image,
      amount: amount
    )
  }

  private static func blend(
    foreground: CIImage,
    background: CIImage,
    amount: Double
  ) throws -> CIImage {
    let weightedForeground = foreground.applyingFilter(
      "CIColorMatrix",
      parameters: [
        "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
        "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
        "inputBVector": CIVector(x: 0, y: 0, z: 1, w: 0),
        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: amount),
        "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
      ]
    )
    guard
      let output = CIFilter(
        name: "CISourceOverCompositing",
        parameters: [
          kCIInputImageKey: weightedForeground,
          kCIInputBackgroundImageKey: background,
        ]
      )?.outputImage
    else {
      throw InputColorTransformError.cannotBlendLUT
    }
    return output.cropped(to: background.extent)
  }
}

/// CPU reference implementation of Färg's camera-Log and Intermediate math.
///
/// Production frames use the matching Metal kernels. These scalar functions
/// keep manufacturer reference vectors and the GPU implementation independently
/// testable without turning the CPU path into a second renderer.
nonisolated enum InputColorTransformReference {

  /// Decodes encoded source RGB and converts its linear primaries to
  /// extended-linear Display-P3.
  static func decodeToLinearDisplayP3(
    _ encoded: SIMD3<Double>,
    profile: LUTInputColorProfile
  ) -> SIMD3<Double> {
    guard let specification = profile.cameraLogSpecification else {
      return encoded
    }
    let linear = SIMD3(
      specification.transfer.decode(encoded.x),
      specification.transfer.decode(encoded.y),
      specification.transfer.decode(encoded.z)
    )
    return specification.linearSourceToDisplayP3.applying(to: linear)
  }

  /// Converts extended-linear Display-P3 RGB to numeric DaVinci Wide Gamut /
  /// Intermediate RGB code values.
  static func encodeDaVinciIntermediate(
    _ linearDisplayP3: SIMD3<Double>
  ) -> SIMD3<Double> {
    let linearDWG = multiply(displayP3ToDaVinciWideGamut, linearDisplayP3)
    return SIMD3(
      encodeDaVinciIntermediateChannel(linearDWG.x),
      encodeDaVinciIntermediateChannel(linearDWG.y),
      encodeDaVinciIntermediateChannel(linearDWG.z)
    )
  }

  /// Evaluates only the selected camera's inverse transfer function.
  static func decodeChannel(
    _ encoded: Double,
    profile: LUTInputColorProfile
  ) -> Double {
    profile.cameraLogSpecification?.transfer.decode(encoded) ?? encoded
  }

  /// Evaluates the DaVinci Intermediate opto-electronic transfer function.
  static func encodeDaVinciIntermediateChannel(_ linear: Double) -> Double {
    if linear > 0.00262409 {
      return (log2(linear + 0.0075) + 7) * 0.07329248
    }
    return linear * 10.44426855
  }

  private typealias Matrix3x3 = (
    SIMD3<Double>,
    SIMD3<Double>,
    SIMD3<Double>
  )

  private static let displayP3ToDaVinciWideGamut: Matrix3x3 = (
    SIMD3(0.673517239497, 0.201591525565, 0.124891234418),
    SIMD3(0.060329060102, 0.750034218489, 0.189636728136),
    SIMD3(0.056543796577, 0.127074171749, 0.816382029064)
  )

  private static func multiply(
    _ matrix: Matrix3x3,
    _ value: SIMD3<Double>
  ) -> SIMD3<Double> {
    SIMD3(
      dot(matrix.0, value),
      dot(matrix.1, value),
      dot(matrix.2, value)
    )
  }

  private static func dot(
    _ lhs: SIMD3<Double>,
    _ rhs: SIMD3<Double>
  ) -> Double {
    lhs.x * rhs.x + lhs.y * rhs.y + lhs.z * rhs.z
  }
}

/// Errors raised while preparing or applying the analytic input transform.
nonisolated enum InputColorTransformError: LocalizedError {
  case missingKernelLibrary
  case cannotLoadKernel(String)
  case cannotApplyKernel
  case cannotBlendLUT

  var errorDescription: String? {
    switch self {
    case .missingKernelLibrary:
      "Färg couldn't find its compiled input-color Metal library."
    case .cannotLoadKernel(let underlying):
      "Färg couldn't load an input-color kernel: \(underlying)"
    case .cannotApplyKernel:
      "Färg couldn't apply the selected input-color transform."
    case .cannotBlendLUT:
      "Färg couldn't blend the transformed LUT result."
    }
  }
}

/// Applies Färg's compiled analytic color kernels to Core Image graphs.
nonisolated enum InputColorTransformRenderer {

  static func decodeCameraLog(
    _ image: CIImage,
    profile: LUTInputColorProfile
  ) throws -> CIImage {
    guard let specification = profile.cameraLogSpecification else {
      throw InputColorTransformError.cannotApplyKernel
    }
    let transfer = specification.transfer
    let matrix = specification.linearSourceToDisplayP3
    guard
      let output = try InputColorTransformKernelStore.cameraLogDecode()
        .apply(
          extent: image.extent,
          arguments: [
            image,
            transfer.kernelCode,
            Self.vector(transfer.kernelParameters0),
            Self.vector(transfer.kernelParameters1),
            Self.vector(matrix.row0),
            Self.vector(matrix.row1),
            Self.vector(matrix.row2),
          ]
        )
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    return output.cropped(to: image.extent)
  }

  private static func vector(_ value: SIMD4<Double>) -> CIVector {
    CIVector(
      x: CGFloat(value.x),
      y: CGFloat(value.y),
      z: CGFloat(value.z),
      w: CGFloat(value.w)
    )
  }

  private static func vector(_ value: SIMD3<Double>) -> CIVector {
    CIVector(
      x: CGFloat(value.x),
      y: CGFloat(value.y),
      z: CGFloat(value.z)
    )
  }

  static func encodeDaVinciIntermediate(
    _ image: CIImage
  ) throws -> CIImage {
    guard
      let output = try InputColorTransformKernelStore.davinciIntermediateEncode()
        .apply(extent: image.extent, arguments: [image])
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    return output.cropped(to: image.extent)
  }
}

/// Loads the two stitchable Core Image kernels from the app Metal library once.
private nonisolated enum InputColorTransformKernelStore {

  static func cameraLogDecode() throws -> CIColorKernel {
    try loadedKernels.get().cameraLogDecode
  }

  static func davinciIntermediateEncode() throws -> CIColorKernel {
    try loadedKernels.get().davinciIntermediateEncode
  }

  private struct Kernels: @unchecked Sendable {
    let cameraLogDecode: CIColorKernel
    let davinciIntermediateEncode: CIColorKernel
  }

  private static let loadedKernels: Result<Kernels, InputColorTransformError> = {
    guard
      let url = Bundle.main.url(
        forResource: "default",
        withExtension: "metallib"
      ),
      let data = try? Data(contentsOf: url)
    else {
      return .failure(.missingKernelLibrary)
    }
    do {
      return .success(
        Kernels(
          cameraLogDecode: try CIColorKernel(
            functionName: "cameraLogDecode",
            fromMetalLibraryData: data
          ),
          davinciIntermediateEncode: try CIColorKernel(
            functionName: "davinciIntermediateEncode",
            fromMetalLibraryData: data
          )
        )
      )
    } catch {
      return .failure(.cannotLoadKernel(String(describing: error)))
    }
  }()
}
