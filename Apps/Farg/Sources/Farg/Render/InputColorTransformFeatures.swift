//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics
import CoreImage
import Foundation

/// Decodes one explicitly selected camera Log color space into Färg's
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

  /// The complete camera transfer-and-gamut pairing selected for this clip.
  let inputColorSpace: ColorSpaceDescriptor

  init(inputColorSpace: ColorSpaceDescriptor) {
    precondition(inputColorSpace.cameraLogSpecification != nil)
    self.inputColorSpace = inputColorSpace
  }

  func apply(
    to image: CIImage,
    context: FeatureEvaluationContext
  ) throws -> CIImage {
    try InputColorTransformRenderer.decodeCameraLog(
      image,
      inputColorSpace: inputColorSpace
    )
  }
}

/// Encodes adjusted linear Display-P3 pixels into one LUT's declared Input,
/// evaluates the LUT, decodes its declared Output back into the working space,
/// and blends that result over the adjusted linear source.
///
/// Keeping the conversion and blend in one feature preserves Färg's LUT amount
/// contract: zero is the pre-LUT image and one is the full LUT result. The
/// nested `ColorCubeFeature` continues to own Färg's established Device-RGB
/// cube evaluation, while this wrapper gives the numeric result the exact
/// output interpretation declared by the LUT contract before blending.
nonisolated struct ColorManagedLUTFeature: ImageEffectFeatureType {

  /// Stable identity distinct from the nested LUT's own feature identity.
  let id: FeatureID

  /// Whether this combined input-conversion and LUT stage participates.
  let isEnabled: Bool

  /// User-authored LUT opacity in the closed range zero through one.
  let amount: Double

  /// The selected LUT materialized at full strength.
  let lut: ColorCubeFeature

  /// The numeric color space expected at the cube input.
  let inputColorSpace: ColorSpaceDescriptor

  /// The numeric color space authored at the cube output.
  let outputColorSpace: ColorSpaceDescriptor

  var childFeatures: [any Feature] { [lut] }

  init(
    lut: ColorCubeFeature,
    amount: Double,
    inputColorSpace: ColorSpaceDescriptor,
    outputColorSpace: ColorSpaceDescriptor
  ) {
    precondition(inputColorSpace.supportsLUTInputEncoding)
    precondition(outputColorSpace.supportsLUTOutputDecoding)
    self.id = FeatureID(
      rawValue:
        "farg.color-managed-lut.\(lut.identifier).\(inputColorSpace.id).\(outputColorSpace.id)"
    )
    self.isEnabled = lut.isEnabled
    self.amount = min(max(amount, 0), 1)
    self.inputColorSpace = inputColorSpace
    self.outputColorSpace = outputColorSpace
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
      .encodeLUTInput(image, colorSpace: inputColorSpace)

    let numericLUTResult = try LUTNumericEvaluator.apply(
      lut,
      to: encoded,
      context: context
    )
    let graded = try InputColorTransformRenderer.decodeLUTOutput(
      numericLUTResult,
      colorSpace: outputColorSpace
    )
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

/// Evaluates Farg's selected Input strategy and fixed Look LUT role.
///
/// Every cube runs at full strength. The pure ``ColorGradePipelinePlan`` owns
/// boundary decisions, while this feature only executes its ordered transforms
/// over the matching materialized LUT payloads.
nonisolated struct ColorGradePipelineFeature: ImageEffectFeatureType {

  /// Stable feature identity derived from the selected fixed pipeline.
  let id: FeatureID

  /// A compiled plan always participates when it contains an operation.
  let isEnabled: Bool

  /// The boundary and evaluation operations shared with diagnostics.
  let plan: ColorGradePipelinePlan

  /// The full-strength materialized Base LUT, when selected and active.
  let baseLUT: ColorCubeFeature?

  /// The full-strength materialized Look LUT, when selected.
  let lookLUT: ColorCubeFeature?

  var childFeatures: [any Feature] {
    [baseLUT, lookLUT].compactMap { $0 }
  }

  init(
    plan: ColorGradePipelinePlan,
    baseLUT: ColorCubeFeature?,
    lookLUT: ColorCubeFeature?
  ) {
    precondition(
      plan.operations.contains(.applyLUT(.base)) == (baseLUT != nil),
      "The Base LUT feature must match the compiled pipeline."
    )
    precondition(
      plan.operations.contains(.applyLUT(.look)) == (lookLUT != nil),
      "The Look LUT feature must match the compiled pipeline."
    )
    self.id = FeatureID(
      rawValue: [
        "farg.color-grade-pipeline",
        plan.inputConversionMode.rawValue,
        baseLUT?.identifier ?? "no-base",
        lookLUT?.identifier ?? "no-look",
      ].joined(separator: ".")
    )
    self.isEnabled = plan.isActive
    self.plan = plan
    self.baseLUT = baseLUT.map {
      Self.roleScopedFeature($0, role: .base)
    }
    self.lookLUT = lookLUT.map {
      Self.roleScopedFeature($0, role: .look)
    }
  }

  /// Gives each fixed role an independent tree identity without changing the
  /// LUT's stable library identifier or decoded cube payload.
  ///
  /// Brightroom rejects duplicate child feature IDs. Role scoping is therefore
  /// required when the same library LUT intentionally occupies Base and Look.
  private static func roleScopedFeature(
    _ lut: ColorCubeFeature,
    role: ColorGradeLUTRole
  ) -> ColorCubeFeature {
    ColorCubeFeature(
      id: FeatureID(
        rawValue: "farg.color-grade.\(role.rawValue).\(lut.identifier)"
      ),
      isEnabled: lut.isEnabled,
      name: lut.name,
      identifier: lut.identifier,
      amount: 1,
      dimension: lut.dimension,
      cubeData: lut.cubeData
    )
  }

  func validate() throws {
    try baseLUT?.validate()
    try lookLUT?.validate()
  }

  func apply(
    to image: CIImage,
    context: FeatureEvaluationContext
  ) throws -> CIImage {
    var result = image
    for operation in plan.operations {
      switch operation {
      case .encode(let colorSpace):
        result = try InputColorTransformRenderer.encodeLUTInput(
          result,
          colorSpace: colorSpace
        )
      case .decode(let colorSpace):
        result = try InputColorTransformRenderer.decodeLUTOutput(
          result,
          colorSpace: colorSpace
        )
      case .applyLUT(let role):
        let lut: ColorCubeFeature?
        switch role {
        case .base:
          lut = baseLUT
        case .look:
          lut = lookLUT
        }
        guard let lut else {
          throw InputColorTransformError.cannotApplyKernel
        }
        result = try LUTNumericEvaluator.apply(
          lut,
          to: result,
          context: context
        )
      }
    }
    return result
  }
}

/// Preserves raw RGB lookup coordinates across Brightroom's Device-RGB cube.
private nonisolated enum LUTNumericEvaluator {

  static func apply(
    _ lut: ColorCubeFeature,
    to image: CIImage,
    context: FeatureEvaluationContext
  ) throws -> CIImage {
    let cubeColorSpace = CGColorSpaceCreateDeviceRGB()
    guard
      let cubeInput = image.matchedToWorkingSpace(from: cubeColorSpace)
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    let deviceRGBResult = try lut.apply(to: cubeInput, context: context)
    guard
      let numericResult = deviceRGBResult.matchedFromWorkingSpace(
        to: cubeColorSpace
      )
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    return numericResult.cropped(to: image.extent)
  }
}

/// Source-compatible name retained for the pre-contract DWG/Intermediate path.
///
/// New production call sites should provide an explicit Input and Output to
/// `ColorManagedLUTFeature`.
typealias DaVinciIntermediateLUTFeature = ColorManagedLUTFeature

extension ColorManagedLUTFeature {

  init(lut: ColorCubeFeature, amount: Double) {
    self.init(
      lut: lut,
      amount: amount,
      inputColorSpace: .DaVinci.wideGamutIntermediate,
      outputColorSpace: .Standard.rec709Gamma24
    )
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
    inputColorSpace: ColorSpaceDescriptor
  ) -> SIMD3<Double> {
    guard let specification = inputColorSpace.cameraLogSpecification else {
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

  /// Decodes DaVinci Intermediate and converts DWG primaries to linear P3.
  static func decodeDaVinciIntermediate(
    _ encoded: SIMD3<Double>
  ) -> SIMD3<Double> {
    let linearDWG = SIMD3(
      decodeDaVinciIntermediateChannel(encoded.x),
      decodeDaVinciIntermediateChannel(encoded.y),
      decodeDaVinciIntermediateChannel(encoded.z)
    )
    return multiply(daVinciWideGamutToDisplayP3, linearDWG)
  }

  /// Converts linear Display-P3 into one camera Log LUT-input encoding.
  static func encodeCameraLog(
    _ linearDisplayP3: SIMD3<Double>,
    inputColorSpace: ColorSpaceDescriptor
  ) -> SIMD3<Double> {
    guard let specification = inputColorSpace.cameraLogSpecification else {
      return linearDisplayP3
    }
    let sourceLinear = specification.linearDisplayP3ToSource.applying(
      to: linearDisplayP3
    )
    return SIMD3(
      specification.transfer.encode(sourceLinear.x),
      specification.transfer.encode(sourceLinear.y),
      specification.transfer.encode(sourceLinear.z)
    )
  }

  /// Converts linear Display-P3 into display-referred Rec.709 / Gamma 2.4.
  static func encodeRec709Gamma24(
    _ linearDisplayP3: SIMD3<Double>
  ) -> SIMD3<Double> {
    let linearRec709 = multiply(displayP3ToRec709, linearDisplayP3)
    return SIMD3(
      encodeGamma24(linearRec709.x),
      encodeGamma24(linearRec709.y),
      encodeGamma24(linearRec709.z)
    )
  }

  /// Evaluates only the selected camera's inverse transfer function.
  static func decodeChannel(
    _ encoded: Double,
    inputColorSpace: ColorSpaceDescriptor
  ) -> Double {
    inputColorSpace.cameraLogSpecification?.transfer.decode(encoded) ?? encoded
  }

  /// Evaluates the DaVinci Intermediate opto-electronic transfer function.
  static func encodeDaVinciIntermediateChannel(_ linear: Double) -> Double {
    if linear > 0.00262409 {
      return (log2(linear + 0.0075) + 7) * 0.07329248
    }
    return linear * 10.44426855
  }

  /// Evaluates the inverse DaVinci Intermediate transfer function.
  static func decodeDaVinciIntermediateChannel(_ encoded: Double) -> Double {
    if encoded > 0.027406700659369 {
      return pow(2, encoded / 0.07329248 - 7) - 0.0075
    }
    return encoded / 10.44426855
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

  private static let daVinciWideGamutToDisplayP3: Matrix3x3 = (
    SIMD3(1.531543717448730, -0.387184954273267, -0.144358760151243),
    SIMD3(-0.100317668947894, 1.413254736652383, -0.312937078080384),
    SIMD3(-0.090461951740329, -0.193163570760066, 1.283625527103028)
  )

  private static let displayP3ToRec709: Matrix3x3 = (
    SIMD3(1.224940176280560, -0.224940176280560, 0),
    SIMD3(-0.042056954709687, 1.042056954709689, 0),
    SIMD3(-0.019637554590334, -0.078636045550631, 1.098273600140967)
  )

  private static func encodeGamma24(_ linear: Double) -> Double {
    copysign(pow(abs(linear), 1 / 2.4), linear)
  }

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

  /// Decodes one LUT's declared numeric Output into linear Display-P3.
  static func decodeLUTOutput(
    _ image: CIImage,
    colorSpace: ColorSpaceDescriptor
  ) throws -> CIImage {
    if colorSpace == .Standard.rec709Gamma24 {
      guard
        let output = image.matchedToWorkingSpace(
          from: FargVideoOutputColorSpace.rec709.lutResultColorSpace
        )
      else {
        throw InputColorTransformError.cannotApplyKernel
      }
      return output.cropped(to: image.extent)
    }
    if colorSpace == .DaVinci.wideGamutIntermediate {
      return try decodeDaVinciIntermediate(image)
    }
    if colorSpace.cameraLogSpecification != nil {
      return try decodeCameraLog(image, inputColorSpace: colorSpace)
    }
    throw InputColorTransformError.cannotApplyKernel
  }

  static func encodeLUTInput(
    _ image: CIImage,
    colorSpace: ColorSpaceDescriptor
  ) throws -> CIImage {
    if colorSpace == .DaVinci.wideGamutIntermediate {
      return try encodeDaVinciIntermediate(image)
    }
    if colorSpace == .Standard.rec709Gamma24 {
      return try encodeRec709Gamma24(image)
    }
    if colorSpace.cameraLogSpecification != nil {
      return try encodeCameraLog(image, inputColorSpace: colorSpace)
    }
    throw InputColorTransformError.cannotApplyKernel
  }

  static func decodeCameraLog(
    _ image: CIImage,
    inputColorSpace: ColorSpaceDescriptor
  ) throws -> CIImage {
    guard let specification = inputColorSpace.cameraLogSpecification else {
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

  static func encodeCameraLog(
    _ image: CIImage,
    inputColorSpace: ColorSpaceDescriptor
  ) throws -> CIImage {
    guard let specification = inputColorSpace.cameraLogSpecification else {
      throw InputColorTransformError.cannotApplyKernel
    }
    let transfer = specification.transfer
    let matrix = specification.linearDisplayP3ToSource
    guard
      let output = try InputColorTransformKernelStore.cameraLogEncode()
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

  static func decodeDaVinciIntermediate(
    _ image: CIImage
  ) throws -> CIImage {
    guard
      let output = try InputColorTransformKernelStore.davinciIntermediateDecode()
        .apply(extent: image.extent, arguments: [image])
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    return output.cropped(to: image.extent)
  }

  static func encodeRec709Gamma24(
    _ image: CIImage
  ) throws -> CIImage {
    guard
      let output = try InputColorTransformKernelStore.rec709Gamma24Encode()
        .apply(extent: image.extent, arguments: [image])
    else {
      throw InputColorTransformError.cannotApplyKernel
    }
    return output.cropped(to: image.extent)
  }
}

/// Loads Färg's color kernels from the shared Core Image Metal library.
private nonisolated enum InputColorTransformKernelStore {

  static func cameraLogDecode() throws -> CIColorKernel {
    try loadedKernels.get().cameraLogDecode
  }

  static func cameraLogEncode() throws -> CIColorKernel {
    try loadedKernels.get().cameraLogEncode
  }

  static func davinciIntermediateEncode() throws -> CIColorKernel {
    try loadedKernels.get().davinciIntermediateEncode
  }

  static func davinciIntermediateDecode() throws -> CIColorKernel {
    try loadedKernels.get().davinciIntermediateDecode
  }

  static func rec709Gamma24Encode() throws -> CIColorKernel {
    try loadedKernels.get().rec709Gamma24Encode
  }

  private struct Kernels: @unchecked Sendable {
    let cameraLogDecode: CIColorKernel
    let cameraLogEncode: CIColorKernel
    let davinciIntermediateEncode: CIColorKernel
    let davinciIntermediateDecode: CIColorKernel
    let rec709Gamma24Encode: CIColorKernel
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
          cameraLogEncode: try CIColorKernel(
            functionName: "cameraLogEncode",
            fromMetalLibraryData: data
          ),
          davinciIntermediateEncode: try CIColorKernel(
            functionName: "davinciIntermediateEncode",
            fromMetalLibraryData: data
          ),
          davinciIntermediateDecode: try CIColorKernel(
            functionName: "davinciIntermediateDecode",
            fromMetalLibraryData: data
          ),
          rec709Gamma24Encode: try CIColorKernel(
            functionName: "rec709Gamma24Encode",
            fromMetalLibraryData: data
          )
        )
      )
    } catch {
      return .failure(.cannotLoadKernel(String(describing: error)))
    }
  }()
}
