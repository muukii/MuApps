import BrightroomParametric
import Camera
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import FargMotionBlur
import Foundation
import Testing
import ToneCurveUI

@testable import Farg
@testable import FargCamera
@testable import FargMedia

/// Manufacturer white-paper vectors and Blackmagic Design's DWG/Intermediate
/// reference values. Expected numbers are fixed independently of production
/// helpers so a shared typo in CPU and Metal code cannot make this suite pass.
@Suite("LUT input color transforms")
struct InputColorTransformTests {

  @Test
  func publishedInverseTransferVectors() {
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.09,
        inputColorSpace: .Leica.lLogBT2020
      ),
      0
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.138,
        inputColorSpace: .Leica.lLogBT2020
      ),
      0.006
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.435313904044,
        inputColorSpace: .Leica.lLogBT2020
      ),
      0.18
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        1,
        inputColorSpace: .Leica.lLogBT2020
      ),
      23.300931406664585
    )

    expectClose(
      InputColorTransformReference.decodeChannel(
        0.09055934,
        inputColorSpace: .Insta360.iLog10BitBT2020
      ),
      0
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.154402,
        inputColorSpace: .Insta360.iLog10BitBT2020
      ),
      0.011048551979189218,
      tolerance: 1e-12
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.422003339715,
        inputColorSpace: .Insta360.iLog10BitBT2020
      ),
      0.18
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        1,
        inputColorSpace: .Insta360.iLog10BitBT2020
      ),
      22.0000984415578
    )

    for colorSpace in [
      ColorSpaceDescriptor.Apple.appleLogBT2020,
      .Apple.appleLog2WideGamut,
    ] {
      expectClose(
        InputColorTransformReference.decodeChannel(
          0,
          inputColorSpace: colorSpace
        ),
        -0.05641088
      )
      expectClose(
        InputColorTransformReference.decodeChannel(
          0.20855531595464202,
          inputColorSpace: colorSpace
        ),
        0.009999999562404,
        tolerance: 1e-12
      )
      expectClose(
        InputColorTransformReference.decodeChannel(
          0.488272458527,
          inputColorSpace: colorSpace
        ),
        0.18
      )
      expectClose(
        InputColorTransformReference.decodeChannel(
          1,
          inputColorSpace: colorSpace
        ),
        12.000002102816
      )
    }

    // ARRI LogC3 and DJI both assign the exact cut value to the linear branch.
    // Fixed values from the published rounded coefficients guard that equality
    // separately from the otherwise near-continuous logarithmic branch.
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.149657834105,
        inputColorSpace: .ARRI.logC3EI800WideGamut3
      ),
      0.010591,
      tolerance: 1e-12
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.14,
        inputColorSpace: .DJI.dLogDGamutZenmuseX9
      ),
      0.007817427385892,
      tolerance: 1e-12
    )
  }

  @Test
  func publishedMiddleGrayReferencesCoverEveryAnalyticProfile() {
    let logC3ColorSpaces: [ColorSpaceDescriptor] = [
      .ARRI.logC3EI160WideGamut3,
      .ARRI.logC3EI200WideGamut3,
      .ARRI.logC3EI250WideGamut3,
      .ARRI.logC3EI320WideGamut3,
      .ARRI.logC3EI400WideGamut3,
      .ARRI.logC3EI500WideGamut3,
      .ARRI.logC3EI640WideGamut3,
      .ARRI.logC3EI800WideGamut3,
      .ARRI.logC3EI1000WideGamut3,
      .ARRI.logC3EI1280WideGamut3,
      .ARRI.logC3EI1600WideGamut3,
    ]
    let references:
      [(
        colorSpaces: [ColorSpaceDescriptor],
        encoded: Double,
        tolerance: Double
      )] = [
        (
          [.Apple.appleLogBT2020, .Apple.appleLog2WideGamut],
          0.488272458527,
          1e-8
        ),
        (logC3ColorSpaces, 400.0 / 1023, 1e-6),
        ([.ARRI.logC4WideGamut4], 0.2783958365, 1e-8),
        ([.BlackmagicDesign.filmGen5WideGamutGen45], 0.383561643835616, 1e-8),
        (
          [.Canon.canonLogBT709, .Canon.canonLogCinemaGamut],
          351.0 / 1023,
          0.001
        ),
        (
          [
            .Canon.canonLog2BT709,
            .Canon.canonLog2BT2020,
            .Canon.canonLog2CinemaGamut,
          ],
          407.0 / 1023,
          0.001
        ),
        (
          [
            .Canon.canonLog3BT709,
            .Canon.canonLog3BT2020,
            .Canon.canonLog3CinemaGamut,
          ],
          351.0 / 1023,
          0.001
        ),
        ([.DJI.dLogDGamutZenmuseX9], 408.0 / 1023, 0.0002),
        ([.Fujifilm.fLogFGamut], 470.0 / 1023, 0.0002),
        (
          [.Fujifilm.fLog2FGamut, .Fujifilm.fLog2CFGamutC],
          400.0 / 1023,
          0.000002
        ),
        ([.GoPro.gpLog2BT2020], 0.541601097159814, 1e-8),
        ([.Insta360.iLog10BitBT2020], 0.422003339715, 1e-8),
        ([.Leica.lLogBT2020], 0.435313904044, 1e-8),
        ([.Nikon.nLogBT2020], 372.032 / 1023, 1e-6),
        ([.Panasonic.vLogVGamut], 433.0 / 1023, 0.0002),
        ([.RED.log3G10WideGamutRGB], 1.0 / 3, 1e-6),
        (
          [.Sony.sLog3SGamut3, .Sony.sLog3SGamut3Cine],
          420.0 / 1023,
          1e-8
        ),
      ]

    var coveredColorSpaces: Set<ColorSpaceDescriptor> = []
    for reference in references {
      for colorSpace in reference.colorSpaces {
        #expect(
          coveredColorSpaces.insert(colorSpace).inserted,
          "Duplicate middle-gray reference for \(colorSpace.id)"
        )
        expectClose(
          InputColorTransformReference.decodeChannel(
            reference.encoded,
            inputColorSpace: colorSpace
          ),
          0.18,
          tolerance: reference.tolerance
        )
      }
    }

    #expect(coveredColorSpaces == Set(ColorSpaceDescriptor.lutInputOptions))
  }

  @Test
  func davinciIntermediateReferenceVectors() {
    let vectors: [(linear: Double, expected: Double, tolerance: Double)] = [
      (-0.01, -0.1044426855, 1e-8),
      (0, 0, 1e-8),
      (0.00262409, 0.027406700659, 1e-12),
      (0.18, 0.336043272385, 1e-8),
      (1, 0.513837441116, 1e-8),
    ]
    for vector in vectors {
      let encoded =
        InputColorTransformReference.encodeDaVinciIntermediateChannel(
          vector.linear
        )
      expectClose(
        encoded,
        vector.expected,
        tolerance: vector.tolerance
      )
      expectClose(
        InputColorTransformReference.decodeDaVinciIntermediateChannel(encoded),
        vector.linear,
        tolerance: max(vector.tolerance, 1e-9)
      )
    }
  }

  @Test
  func chromaticEndToEndVectorsPreserveMatrixDirectionAndGamut() {
    let bt2020Expected = SIMD3(
      0.502570617273,
      0.334764607132,
      0.282345911325
    )
    let appleWideGamutExpected = SIMD3(
      0.506777435596,
      0.345122949376,
      0.261529829585
    )
    let vectors:
      [(
        colorSpace: ColorSpaceDescriptor,
        encoded: SIMD3<Double>,
        expected: SIMD3<Double>
      )] = [
        (
          .Leica.lLogBT2020,
          SIMD3(0.631797439630, 0.435313904044, 0.214988442286),
          bt2020Expected
        ),
        (
          .Insta360.iLog10BitBT2020,
          SIMD3(0.625202222335, 0.422003339715, 0.197502192991),
          bt2020Expected
        ),
        (
          .Apple.appleLogBT2020,
          SIMD3(0.694552983055, 0.488272458527, 0.259322730164),
          bt2020Expected
        ),
        (
          .Apple.appleLog2WideGamut,
          SIMD3(0.694552983055, 0.488272458527, 0.259322730164),
          appleWideGamutExpected
        ),
      ]

    for vector in vectors {
      let linearP3 = InputColorTransformReference.decodeToLinearDisplayP3(
        vector.encoded,
        inputColorSpace: vector.colorSpace
      )
      let actual = InputColorTransformReference.encodeDaVinciIntermediate(
        linearP3
      )
      expectClose(actual, vector.expected)
    }
  }

  @Test
  func publishedSourceGamutVectorsPreserveEveryAdditionalMatrix() throws {
    let linearSource = SIMD3(0.37, 0.18, 0.05)
    let vectors:
      [(
        colorSpace: ColorSpaceDescriptor,
        expectedLinearP3: SIMD3<Double>
      )] = [
        (
          .Canon.canonLogBT709,
          SIMD3(0.336267774055729, 0.186306897781682, 0.064878109117074)
        ),
        (
          .ARRI.logC3EI800WideGamut3,
          SIMD3(0.445059488940531, 0.210769908208042, 0.035562523974078)
        ),
        (
          .ARRI.logC4WideGamut4,
          SIMD3(0.484001940894738, 0.171550130613105, 0.044747289586780)
        ),
        (
          .BlackmagicDesign.filmGen5WideGamutGen45,
          SIMD3(0.433037527918816, 0.206727293441217, 0.023404851252803)
        ),
        (
          .Canon.canonLogCinemaGamut,
          SIMD3(0.493851256167086, 0.191791066557344, 0.011457986336405)
        ),
        (
          .DJI.dLogDGamutZenmuseX9,
          SIMD3(0.454001056043373, 0.202601163585591, 0.027422894547766)
        ),
        (
          .Fujifilm.fLog2CFGamutC,
          SIMD3(0.511494671517468, 0.169109676301661, 0.044852752244122)
        ),
        (
          .Panasonic.vLogVGamut,
          SIMD3(0.471562209737082, 0.177704436747836, 0.041053233451599)
        ),
        (
          .RED.log3G10WideGamutRGB,
          SIMD3(0.499867393135092, 0.200639749938844, -0.024188259841518)
        ),
        (
          .Sony.sLog3SGamut3,
          SIMD3(0.480468046571493, 0.181620341110924, 0.041918396602519)
        ),
        (
          .Sony.sLog3SGamut3Cine,
          SIMD3(0.443025258304969, 0.187935644239244, 0.030765827537119)
        ),
      ]

    for vector in vectors {
      let specification = try #require(
        vector.colorSpace.cameraLogSpecification
      )
      expectClose(
        specification.linearSourceToDisplayP3.applying(to: linearSource),
        vector.expectedLinearP3,
        tolerance: 1e-12
      )
    }
  }

  @Test
  func appleLog2DoesNotClampNegativeWideGamutChannels() {
    let encodedPureBlue = SIMD3(
      0.150476452301,
      0.150476452301,
      0.694552983055
    )
    let linearP3 = InputColorTransformReference.decodeToLinearDisplayP3(
      encodedPureBlue,
      inputColorSpace: .Apple.appleLog2WideGamut
    )
    let actual = InputColorTransformReference.encodeDaVinciIntermediate(
      linearP3
    )
    expectClose(
      actual,
      SIMD3(-0.280756945048, 0.222253720589, 0.499146154129)
    )
  }

  @Test
  func cameraLogDecodeAndEncodeRoundTripEverySupportedLUTInput() {
    let encoded = SIMD3(0.21, 0.43, 0.67)
    for colorSpace in ColorSpaceDescriptor.lutInputOptions {
      let linearP3 = InputColorTransformReference.decodeToLinearDisplayP3(
        encoded,
        inputColorSpace: colorSpace
      )
      let roundTrip = InputColorTransformReference.encodeCameraLog(
        linearP3,
        inputColorSpace: colorSpace
      )
      expectClose(roundTrip, encoded, tolerance: 1e-9)
    }
  }

  @Test
  func metalKernelsMatchTheIndependentlyVerifiedCPUReference() throws {
    let encoded = SIMD3(0.625202222335, 0.422003339715, 0.197502192991)
    for colorSpace in ColorSpaceDescriptor.lutInputOptions {
      let source = Self.makeUnmanagedImage(encoded)
      let decoded = try InputColorTransformRenderer.decodeCameraLog(
        source,
        inputColorSpace: colorSpace
      )
      let reencoded = try InputColorTransformRenderer.encodeCameraLog(
        decoded,
        inputColorSpace: colorSpace
      )
      let output = try InputColorTransformRenderer.encodeDaVinciIntermediate(
        decoded
      )
      let actualRoundTrip = Self.sample(reencoded)
      let actual = Self.sample(output)
      let expected = InputColorTransformReference.encodeDaVinciIntermediate(
        InputColorTransformReference.decodeToLinearDisplayP3(
          encoded,
          inputColorSpace: colorSpace
        )
      )

      expectClose(actualRoundTrip, encoded, tolerance: 0.002)
      expectClose(actual, expected, tolerance: 0.002)
      #expect(output.extent == source.extent)
    }

    let linearP3 = SIMD3(0.18, 0.37, 0.05)
    let rec709Output = try InputColorTransformRenderer.encodeRec709Gamma24(
      Self.makeUnmanagedImage(linearP3)
    )
    expectClose(
      Self.sample(rec709Output),
      InputColorTransformReference.encodeRec709Gamma24(linearP3),
      tolerance: 0.002
    )

    let davinciOutput = try InputColorTransformRenderer.encodeDaVinciIntermediate(
      Self.makeUnmanagedImage(linearP3)
    )
    let decodedDaVinciOutput = try InputColorTransformRenderer.decodeLUTOutput(
      davinciOutput,
      colorSpace: .DaVinci.wideGamutIntermediate
    )
    expectClose(
      Self.sample(decodedDaVinciOutput),
      linearP3,
      tolerance: 0.002
    )
  }

  @Test
  func lutOutputUsesRec709MasteringBeforeCoreMediaDelivery() throws {
    var cubeValues: [Float] = []
    cubeValues.reserveCapacity(2 * 2 * 2 * 4)
    for _ in 0..<(2 * 2 * 2) {
      cubeValues.append(contentsOf: [0.5, 0.5, 0.5, 1])
    }
    let cubeData = cubeValues.withUnsafeBufferPointer { Data(buffer: $0) }
    let lut = ColorCubeFeature(
      name: "Rec.709 Output Probe",
      id: "rec709-output-probe",
      intensity: 1,
      dimension: 2,
      cubeData: cubeData
    )
    let feature = DaVinciIntermediateLUTFeature(lut: lut, amount: 1)
    let source = Self.makeUnmanagedImage(SIMD3(repeating: 0.18))

    let output = try FeatureRenderer().makeImage(
      from: source,
      feature: feature
    )
    let actual = Self.sample(
      output,
      colorSpace: FargVideoOutputColorSpace.rec709.coreMediaDeliveryColorSpace
    )

    // A Rec.709 mastering value of 0.5 becomes approximately 0.43018 in
    // CoreMedia709. Leaving Brightroom's Device-RGB output interpretation in
    // place produces approximately 0.45757 instead.
    expectClose(
      actual,
      SIMD3(repeating: 0.4301783),
      tolerance: 0.001
    )
  }

  @Test
  func lutOutputDecodesDaVinciIntermediateBeforeBlending() throws {
    let expectedLinearP3 = SIMD3(0.18, 0.37, 0.05)
    let encodedOutput = InputColorTransformReference.encodeDaVinciIntermediate(
      expectedLinearP3
    )
    var cubeValues: [Float] = []
    cubeValues.reserveCapacity(2 * 2 * 2 * 4)
    for _ in 0..<(2 * 2 * 2) {
      cubeValues.append(
        contentsOf: [
          Float(encodedOutput.x),
          Float(encodedOutput.y),
          Float(encodedOutput.z),
          1,
        ]
      )
    }
    let cubeData = cubeValues.withUnsafeBufferPointer { Data(buffer: $0) }
    let lut = ColorCubeFeature(
      name: "DaVinci Output Probe",
      id: "davinci-output-probe",
      intensity: 1,
      dimension: 2,
      cubeData: cubeData
    )
    let feature = ColorManagedLUTFeature(
      lut: lut,
      amount: 1,
      inputColorSpace: .Standard.rec709Gamma24,
      outputColorSpace: .DaVinci.wideGamutIntermediate
    )

    let output = try FeatureRenderer().makeImage(
      from: Self.makeUnmanagedImage(SIMD3(repeating: 0.1)),
      feature: feature
    )

    // CIColorCubeWithColorSpace crosses Device RGB twice and Farg's shared
    // context evaluates the graph in half-float, so this integration boundary
    // has a wider tolerance than the direct Metal-kernel round-trip above.
    expectClose(Self.sample(output), expectedLinearP3, tolerance: 0.005)
  }

  private static func makeUnmanagedImage(
    _ value: SIMD3<Double>
  ) -> CIImage {
    let components: [Float] = [
      Float(value.x),
      Float(value.y),
      Float(value.z),
      1,
    ]
    let data = components.withUnsafeBytes { bytes in
      Data(bytes: bytes.baseAddress!, count: bytes.count)
    }
    return CIImage(
      bitmapData: data,
      bytesPerRow: MemoryLayout<Float>.stride * 4,
      size: CGSize(width: 1, height: 1),
      format: .RGBAf,
      colorSpace: nil
    )
  }

  private static func sample(
    _ image: CIImage,
    colorSpace: CGColorSpace? = nil
  ) -> SIMD3<Double> {
    var components = [Float](repeating: 0, count: 4)
    components.withUnsafeMutableBytes { bytes in
      FargCIContext.shared.render(
        image,
        toBitmap: bytes.baseAddress!,
        rowBytes: MemoryLayout<Float>.stride * 4,
        bounds: image.extent,
        format: .RGBAf,
        colorSpace: colorSpace
      )
    }
    return SIMD3(
      Double(components[0]),
      Double(components[1]),
      Double(components[2])
    )
  }
}

@Suite("LUT input recipe state", .serialized)
@MainActor
struct LUTInputRecipeTests {

  @Test
  func officialInputColorSpaceLabelsStayExplicit() {
    let labels = ["As Recorded"] + ColorSpaceDescriptor.lutInputOptions.map(\.name)
    #expect(
      labels == [
        "As Recorded",
        "Apple Log / BT.2020",
        "Apple Log 2 / Apple Wide Gamut",
        "ARRI LogC3 / AWG3 (EI 160)",
        "ARRI LogC3 / AWG3 (EI 200)",
        "ARRI LogC3 / AWG3 (EI 250)",
        "ARRI LogC3 / AWG3 (EI 320)",
        "ARRI LogC3 / AWG3 (EI 400)",
        "ARRI LogC3 / AWG3 (EI 500)",
        "ARRI LogC3 / AWG3 (EI 640)",
        "ARRI LogC3 / AWG3 (EI 800)",
        "ARRI LogC3 / AWG3 (EI 1000)",
        "ARRI LogC3 / AWG3 (EI 1280)",
        "ARRI LogC3 / AWG3 (EI 1600)",
        "ARRI LogC4 / AWG4",
        "Blackmagic Film Gen 5 / Wide Gamut",
        "Canon Log / BT.709",
        "Canon Log / Cinema Gamut",
        "Canon Log 2 / BT.709",
        "Canon Log 2 / BT.2020",
        "Canon Log 2 / Cinema Gamut",
        "Canon Log 3 / BT.709",
        "Canon Log 3 / BT.2020",
        "Canon Log 3 / Cinema Gamut",
        "DJI D-Log / D-Gamut (Zenmuse X9)",
        "Fujifilm F-Log / F-Gamut",
        "Fujifilm F-Log2 / F-Gamut",
        "Fujifilm F-Log2 C / F-Gamut C",
        "GoPro GP-Log2 / BT.2020",
        "Insta360 I-Log (10-bit) / BT.2020",
        "Leica L-Log / BT.2020",
        "Nikon N-Log / BT.2020",
        "Panasonic V-Log / V-Log L / V-Gamut",
        "RED Log3G10 / REDWideGamutRGB",
        "Sony S-Log3 / S-Gamut3",
        "Sony S-Log3 / S-Gamut3.Cine",
      ]
    )
  }

  @Test
  func vendorSectionsContainEveryAnalyticColorSpaceExactlyOnce() {
    let groupedColorSpaces = ColorSpaceDescriptor.lutInputVendors.flatMap(
      \.lutInputColorSpaces
    )

    #expect(ColorSpaceDescriptor.all.count == 37)
    #expect(ColorSpaceDescriptor.lutInputOptions.count == 35)
    #expect(groupedColorSpaces.count == Set(groupedColorSpaces).count)
    #expect(
      Set(groupedColorSpaces) == Set(ColorSpaceDescriptor.lutInputOptions)
    )
    #expect(
      ColorSpaceDescriptor.lutInputOptions.allSatisfy {
        $0.cameraLogSpecification != nil
      }
    )
    #expect(
      ColorSpaceDescriptor.lutInputOptions.contains(
        .DaVinci.wideGamutIntermediate
      ) == false
    )
  }

  @Test
  func asRecordedOrdersAdjustmentsFixedGradeAndGrain() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let lut = try fixture.importIdentity()
    try library.setColorSpaceContract(
      for: lut.id,
      inputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id,
      outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
    )
    defer {
      try? library.setColorSpaceContract(
        for: lut.id,
        inputColorSpaceID: nil,
        outputColorSpaceID: nil
      )
    }
    let clip = Self.makeClip()
    let model = Self.makeModel(
      library: library,
      clips: [clip],
      inputConversionMode: .baseLUT,
      selectedBaseLUTID: lut.id
    )
    model.toneCurve = try Self.makeToneCurveValue()

    let recipe = try model.makeRenderRecipe(for: clip)
    let feature = recipe.frame.feature

    #expect(
      Self.memberTypeNames(of: feature) == [
        "ToneCurveFeature",
        "ColorMixerFeature",
        "ColorGradePipelineFeature",
      ]
    )
    // Neutral White Balance and Exposure and the disabled Grain are absent.
    #expect(feature.whiteBalance == nil)
    #expect(feature.exposure == nil)
    #expect(feature.grain == nil)
    let toneCurve = try #require(feature.toneCurve)
    #expect(ToneCurveFeature.RenderKey(activeCurves: toneCurve.curves) != nil)
    let colorGrade = try #require(feature.colorGrade)
    #expect(colorGrade.baseLUT?.id == lut.id)
    #expect(colorGrade.lookLUT == nil)
    #expect(
      colorGrade.plan.operations == [
        .applyLUT(.base),
        .decode(.Standard.rec709Gamma24),
      ]
    )
    #expect(recipe.frame.usesInputColorTransform == false)
    #expect(recipe.frame.sourceColorManagement == .unmanaged)
  }

  @Test
  func asRecordedUnmanagedBaseUsesNumericDirectHandoffs() throws {
    let library = LUTLibrary()
    let importedLUT = try Self.importIdentityLUT(into: library)
    defer { try? library.delete(importedLUT) }
    let clip = Self.makeClip()
    let model = Self.makeModel(
      library: library,
      clips: [clip],
      inputConversionMode: .baseLUT,
      selectedBaseLUTID: importedLUT.id
    )
    model.toneCurve = try Self.makeToneCurveValue()

    let previewRecipe = try library.previewRecipe(for: importedLUT)
    let recipe = try model.makeRenderRecipe(for: clip)
    let feature = recipe.frame.feature

    #expect(previewRecipe.renderMode == .unmanaged(.editorCompatibility))
    #expect(model.selectedBaseLUTID == importedLUT.id)
    #expect(
      Self.memberTypeNames(of: feature) == [
        "ToneCurveFeature",
        "ColorMixerFeature",
        "ColorGradePipelineFeature",
      ]
    )
    // Neutral White Balance and Exposure and the disabled Grain are absent.
    #expect(feature.whiteBalance == nil)
    #expect(feature.exposure == nil)
    #expect(feature.grain == nil)
    let colorGrade = try #require(feature.colorGrade)
    #expect(colorGrade.baseLUT?.id == importedLUT.id)
    #expect(colorGrade.baseLUT?.intensity == 1)
    #expect(colorGrade.plan.operations == [.applyLUT(.base)])
    #expect(recipe.frame.usesInputColorTransform == false)
    #expect(recipe.frame.sourceColorManagement == .unmanaged)
    #expect(recipe.frame.outputColorSpace == .rec709)
    #expect(recipe.frame.colorGradePipeline.inputConversionMode == .baseLUT)
  }

  @Test
  func settingsUnmanagedPreviewAppliesDirectPixelsAndIgnoresSampleInput() async throws {
    let library = LUTLibrary()
    let importedLUT = try Self.importIdentityLUT(into: library)
    defer { try? library.delete(importedLUT) }
    let image = try #require(Self.makeSourceImage())
    let source = LUTPreviewSourceImage(
      id: "settings-unknown-direct",
      image: image
    )
    let compatibilityRecipe = try library.previewRecipe(for: importedLUT)
    let directRecipe = try library.previewRecipe(
      for: importedLUT,
      unmanagedContractRendering: .directPixelValues
    )
    let inputColorSpace = ColorSpaceDescriptor.Apple.appleLog2WideGamut
    let renderer = LUTPreviewRenderer()

    #expect(
      compatibilityRecipe.renderMode == .unmanaged(.editorCompatibility)
    )
    #expect(directRecipe.renderMode == .unmanaged(.directPixelValues))

    let compatibilityResult = try await renderer.render(
      source: source,
      recipe: compatibilityRecipe,
      lutInputColorSpace: inputColorSpace,
      libraryRevision: library.revision
    )
    let directLogResult = try await renderer.render(
      source: source,
      recipe: directRecipe,
      lutInputColorSpace: inputColorSpace,
      libraryRevision: library.revision
    )
    let directEmbeddedResult = try await renderer.render(
      source: source,
      recipe: directRecipe,
      lutInputColorSpace: nil,
      libraryRevision: library.revision
    )

    let compatibilityPixel = Self.rgba8CenterPixel(in: compatibilityResult)
    let directLogPixel = Self.rgba8CenterPixel(in: directLogResult)
    let directEmbeddedPixel = Self.rgba8CenterPixel(in: directEmbeddedResult)
    #expect(directLogPixel == directEmbeddedPixel)
    #expect(directLogPixel != compatibilityPixel)
  }

  @Test
  func baseCandidateIgnoresTheStoredVideoInput() async throws {
    let library = LUTLibrary()
    let base = try Self.importIdentityLUT(into: library)
    defer { try? library.delete(base) }
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: base,
      lookLUT: nil
    )
    let recipe = try library.previewColorGradeRecipe(for: plan)
    let source = LUTPreviewSourceImage(
      id: "base-source-values",
      image: try #require(Self.makeSourceImage())
    )
    let renderer = LUTPreviewRenderer()

    let asRecorded = try await renderer.render(
      source: source,
      recipe: nil,
      colorGradeRecipe: recipe,
      lutInputColorSpace: nil,
      libraryRevision: library.revision
    )
    let storedAppleLog = try await renderer.render(
      source: source,
      recipe: nil,
      colorGradeRecipe: recipe,
      lutInputColorSpace: .Apple.appleLog2WideGamut,
      libraryRevision: library.revision
    )

    #expect(
      Self.unmanagedRGBA8CenterPixel(in: asRecorded)
        == Self.unmanagedRGBA8CenterPixel(in: storedAppleLog)
    )
  }

  @Test
  func unmanagedLookOutputReachesRec709DeliveryWithoutColorMatching() async throws {
    let library = LUTLibrary()
    let look = try Self.importConstantLUT(
      value: SIMD3(0.2, 0.4, 0.7),
      into: library
    )
    defer { try? library.delete(look) }
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .daVinciWideGamutIntermediate,
      baseLUT: nil,
      lookLUT: look
    )
    let recipe = try library.previewColorGradeRecipe(for: plan)
    let source = LUTPreviewSourceImage(
      id: "unmanaged-look-delivery",
      image: try #require(Self.makeSourceImage())
    )

    let result = try await LUTPreviewRenderer().render(
      source: source,
      recipe: nil,
      colorGradeRecipe: recipe,
      libraryRevision: library.revision
    )
    let pixel = Self.unmanagedRGBA8CenterPixel(in: result)

    #expect((50...52).contains(Int(pixel.red)))
    #expect((101...103).contains(Int(pixel.green)))
    #expect((178...180).contains(Int(pixel.blue)))
    #expect(pixel.alpha == 255)
  }

  @Test
  func lutCandidateRendererEvaluatesMixerBeforeTheFixedGrade() async throws {
    let library = LUTLibrary()
    let base = try Self.importConstantLUT(
      value: SIMD3(0.2, 0.4, 0.7),
      into: library
    )
    defer { try? library.delete(base) }
    let plan = try ColorGradePipelinePlan(
      inputConversionMode: .baseLUT,
      baseLUT: base,
      lookLUT: nil
    )
    let recipe = try library.previewColorGradeRecipe(for: plan)
    let source = LUTPreviewSourceImage(
      id: "pre-grade-mixer-order",
      image: try #require(Self.makeSourceImage())
    )
    var mixer = ColorMixerFeature.Bands.neutral
    for band in ColorMixerFeature.Band.allCases {
      mixer[band] = ColorMixerFeature.BandCorrection(luminance: 100)
    }
    let renderer = LUTPreviewRenderer()

    let neutralResult = try await renderer.render(
      source: source,
      recipe: nil,
      colorGradeRecipe: recipe,
      libraryRevision: library.revision
    )
    let adjustedResult = try await renderer.render(
      source: source,
      recipe: nil,
      colorGradeRecipe: recipe,
      colorMixer: mixer,
      libraryRevision: library.revision
    )

    #expect(
      Self.unmanagedRGBA8CenterPixel(in: neutralResult)
        == Self.unmanagedRGBA8CenterPixel(in: adjustedResult)
    )
  }

  @Test
  func analyticSourceDoesNotInferABoundaryForAnUnmanagedBase() throws {
    let library = LUTLibrary()
    let importedLUT = try Self.importIdentityLUT(into: library)
    defer { try? library.delete(importedLUT) }
    let clip = Self.makeClip(inputColorSpace: .Apple.appleLog2WideGamut)
    let model = Self.makeModel(
      library: library,
      clips: [clip],
      inputConversionMode: .baseLUT,
      selectedBaseLUTID: importedLUT.id
    )
    model.toneCurve = try Self.makeToneCurveValue()

    let recipe = try model.makeRenderRecipe(for: clip)
    let feature = recipe.frame.feature

    #expect(
      Self.memberTypeNames(of: feature) == [
        "ToneCurveFeature",
        "ColorMixerFeature",
        "ColorGradePipelineFeature",
      ]
    )
    // Neutral White Balance and Exposure and the disabled Grain are absent.
    #expect(feature.whiteBalance == nil)
    #expect(feature.exposure == nil)
    #expect(feature.grain == nil)
    let colorGrade = try #require(feature.colorGrade)
    #expect(colorGrade.baseLUT?.id == importedLUT.id)
    #expect(colorGrade.baseLUT?.intensity == 1)
    #expect(colorGrade.plan.operations == [.applyLUT(.base)])
    #expect(recipe.frame.usesInputColorTransform == false)
    #expect(recipe.frame.lutInputColorSpace == nil)
    #expect(clip.lutInputColorSpace == .Apple.appleLog2WideGamut)
    #expect(recipe.frame.sourceColorManagement == .unmanaged)
    #expect(recipe.frame.outputColorSpace == .rec709)
  }

  @Test
  func analyticSourceOrdersDecodeAdjustCurveManagedGradeAndGrain() throws {
    let library = LUTLibrary()
    let importedLUT = try Self.importIdentityLUT(into: library)
    defer { try? library.delete(importedLUT) }
    try library.setColorSpaceContract(
      for: importedLUT.id,
      inputColorSpaceID: ColorSpaceDescriptor.Sony.sLog3SGamut3Cine.id,
      outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
    )
    let clip = Self.makeClip(
      inputColorSpace: .Apple.appleLog2WideGamut
    )
    let model = Self.makeModel(
      library: library,
      clips: [clip],
      inputConversionMode: .baseLUT,
      selectedBaseLUTID: importedLUT.id
    )
    model.toneCurve = try Self.makeToneCurveValue()

    let recipe = try model.makeRenderRecipe(for: clip)
    let feature = recipe.frame.feature

    #expect(
      Self.memberTypeNames(of: feature) == [
        "ToneCurveFeature",
        "ColorMixerFeature",
        "ColorGradePipelineFeature",
      ]
    )
    // Neutral White Balance and Exposure and the disabled Grain are absent.
    #expect(feature.whiteBalance == nil)
    #expect(feature.exposure == nil)
    #expect(feature.grain == nil)
    let toneCurve = try #require(feature.toneCurve)
    #expect(ToneCurveFeature.RenderKey(activeCurves: toneCurve.curves) != nil)
    let colorGrade = try #require(feature.colorGrade)
    #expect(colorGrade.baseLUT?.id == importedLUT.id)
    #expect(colorGrade.baseLUT?.intensity == 1)
    #expect(
      colorGrade.plan.operations == [
        .applyLUT(.base),
        .decode(.Standard.rec709Gamma24),
      ]
    )
    #expect(recipe.frame.usesInputColorTransform == false)
    #expect(recipe.frame.lutInputColorSpace == nil)
    #expect(clip.lutInputColorSpace == .Apple.appleLog2WideGamut)
    #expect(recipe.frame.sourceColorManagement == .unmanaged)
    #expect(recipe.frame.outputColorSpace == .rec709)
  }

  @Test
  func cameraAndEditorDeliverTheSamePortraitPixels() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let lut = try fixture.importIdentity()
    let dwg = ColorSpaceDescriptor.DaVinci.wideGamutIntermediate
    try library.setColorSpaceContract(
      for: lut.id, inputColorSpaceID: dwg.id, outputColorSpaceID: dwg.id
    )

    var storage: CVPixelBuffer?
    let status = CVPixelBufferCreate(
      nil, 64, 36, kCVPixelFormatType_32BGRA, nil, &storage
    )
    let buffer = try #require(storage, "Pixel buffer creation failed: \(status)")
    let source = CIImage(color: CIColor(red: 0.65, green: 0.3, blue: 0.2))
      .cropped(to: CGRect(x: 0, y: 0, width: 32, height: 36))
      .composited(over: CIImage(color: .gray))
    let destination = FargVideoOutputColorSpace.rec709.coreMediaDeliveryColorSpace
    FargCIContext.shared.render(
      source, to: buffer, bounds: CGRect(x: 0, y: 0, width: 64, height: 36),
      colorSpace: destination
    )

    func pixels(_ image: CIImage) -> [UInt8] {
      var bytes = [UInt8](repeating: 0, count: 36 * 64 * 4)
      bytes.withUnsafeMutableBytes { storage in
        FargCIContext.shared.render(
          image, toBitmap: storage.baseAddress!, rowBytes: 36 * 4,
          bounds: CGRect(x: 0, y: 0, width: 36, height: 64),
          format: .RGBA8, colorSpace: destination
        )
      }
      return bytes
    }

    let geometry = try VideoPreviewRenderSource.resolveRaw(
      naturalSize: CGSize(width: 64, height: 36),
      preferredTransform: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 36, ty: 0)
    )
    let tenBitBuffer = try Self.makeCameraLogBuffer()
    let profiles: [(VideoRecordingProfile, ColorSpaceDescriptor?)] = [
      (.appleLog2, .Apple.appleLog2WideGamut),
      (.appleLog, .Apple.appleLogBT2020),
      (.standard, nil),
    ]
    for (profile, input) in profiles {
      let sourceBuffer = input == nil ? buffer : tenBitBuffer
      let monitor = try CameraMonitor(profile: profile, lookID: lut.id, library: library)
      let clip = Self.makeClip(inputColorSpace: input)
      let editor = Self.makeModel(library: library, clips: [clip], selectedLookLUTID: lut.id)
      let frame = try editor.makeRenderRecipe(for: clip).frame
      #expect(monitor.recipe.feature == frame.feature)
      #expect(monitor.recipe.sourceColorManagement == frame.sourceColorManagement)
      #expect(monitor.recipe.colorGradePipeline.operations == [
        .encode(dwg), .applyLUT(.look), .decode(dwg),
      ])
      let fitted = try geometry.makeFeatureSourceImage(from: frame.sourceImage(from: sourceBuffer))
      let expected = try FargFrameRenderer(
        outputColorSpace: destination, deliveryMode: frame.colorGradePipeline.deliveryMode
      ).render(fitted, feature: frame.feature, extent: fitted.extent, time: .zero)
      let actual = try monitor.image(from: sourceBuffer, orientation: .right, time: .zero)
      #expect(actual.extent == expected.extent)
      let result = pixels(actual)
      #expect(result[0] != result[result.count - 4])
      #expect(result == pixels(expected))
    }

    // A non-identity cube must actually affect the monitor, without changing its input.
    let constant = try Self.importConstantLUT(value: SIMD3(0.2, 0.4, 0.6), into: library)
    let look = try CameraMonitor(profile: .appleLog, lookID: constant.id, library: library)
    let rec709 = try CameraMonitor(profile: .appleLog, lookID: nil, library: library)
    let before = try pixels(rec709.image(from: tenBitBuffer, orientation: .right, time: .zero))
    let graded = try pixels(look.image(from: tenBitBuffer, orientation: .right, time: .zero))
    #expect(abs(Int(graded[0]) - 51) <= 1)
    #expect(abs(Int(graded[1]) - 102) <= 1)
    #expect(abs(Int(graded[2]) - 153) <= 1)
    #expect(graded != before)
    let after = try pixels(rec709.image(from: tenBitBuffer, orientation: .right, time: .zero))
    #expect(after == before)
  }

  @Test
  func cameraPickerBoundsTheStillAndPreservesLogCodeValues() async throws {
    let source = CIImage(
      cvPixelBuffer: try Self.makeCameraLogBuffer(width: 640, height: 360),
      options: [.colorSpace: NSNull()]
    )
    let input = ColorSpaceDescriptor.Apple.appleLog2WideGamut
    let result = await CameraPreviewStill.makeStill(source, input: input)
    let still = try #require(result)
    #expect(still.inputColorSpace == input)
    #expect(still.image.width == LUTPreviewSourceImage.maximumPixelSize)
    #expect(still.image.height == 169)
    // The left gray patch is 320 in 10-bit video range (64...940).
    let patch = try #require(still.image.cropping(to: CGRect(x: 70, y: 80, width: 4, height: 4)))
    let pixel = Self.unmanagedRGBA8CenterPixel(in: patch)
    #expect(abs(Int(pixel.red) - 75) <= 2)
  }

  @Test
  func cameraRestoresTheLastPreviewForTheCurrentProfile() throws {
    let fixture = LUTLibraryTestFixture()
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
      defaults.removePersistentDomain(forName: suite)
      fixture.removeFiles()
    }
    let library = fixture.library
    let lut = try fixture.importIdentity()

    func reopen() -> CameraCaptureModel {
      let camera = CameraCaptureModel(defaults: defaults)
      camera.restorePreview(profile: .appleLog2, library: library)
      return camera
    }

    let camera = reopen()
    #expect(camera.monitor == nil)
    camera.selectPreview(.look(lut.id), profile: .standard, library: library)
    let graded = reopen()
    #expect(graded.monitor?.look?.id == lut.id)
    #expect(graded.monitor?.recipe.lutInputColorSpace == .Apple.appleLog2WideGamut)
    graded.selectPreview(.rec709, profile: .standard, library: library)
    #expect(graded.monitor?.recipe.outputColorSpace == .rec709)
    #expect(graded.monitor?.recipe.feature.cameraLogDecode == nil)
    let assisted = reopen()
    #expect(assisted.previewSelection == .rec709)
    assisted.selectPreview(.original, profile: .standard, library: library)
    #expect(reopen().monitor == nil)
  }

  @Test(arguments: [true, false])
  func cameraForgetsADeletedOrMovedLook(deleted: Bool) throws {
    let fixture = LUTLibraryTestFixture()
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
      defaults.removePersistentDomain(forName: suite)
      fixture.removeFiles()
    }
    let lut = try fixture.importIdentity()
    let camera = CameraCaptureModel(defaults: defaults)
    camera.selectPreview(.look(lut.id), profile: .appleLog2, library: fixture.library)
    #expect(camera.monitor?.look?.id == lut.id)
    if deleted {
      try fixture.library.delete(lut)
    } else {
      try fixture.library.move(lut, to: .base)
    }

    camera.refreshPreview(profile: .appleLog2, library: fixture.library, state: .recording(startedAt: .now))
    #expect(camera.needsPreviewRefresh)
    #expect(camera.monitor?.movieRecipe?.frame.colorGradePipeline.lookLUT?.id == lut.id)

    let reopened = CameraCaptureModel(defaults: defaults)
    reopened.restorePreview(profile: .standard, library: fixture.library)
    #expect(reopened.monitor == nil)
    #expect(reopened.alertMessage != nil)
    let next = CameraCaptureModel(defaults: defaults)
    next.restorePreview(profile: .standard, library: fixture.library)
    #expect(next.monitor == nil)
    #expect(next.alertMessage == nil)
  }

  @Test(arguments: ColorSpaceDescriptor.lutInputOptions)
  func daVinciStrategyProducesRec709WithoutAnActiveLUT(
    inputColorSpace: ColorSpaceDescriptor
  ) throws {
    let library = LUTLibrary()
    let clip = Self.makeClip(inputColorSpace: inputColorSpace)
    let model = Self.makeModel(library: library, clips: [clip])
    model.toneCurve = try Self.makeToneCurveValue()

    let recipe = try model.makeRenderRecipe(for: clip)
    let feature = recipe.frame.feature

    #expect(
      Self.memberTypeNames(of: feature) == [
        "CameraLogDecodeFeature",
        "ToneCurveFeature",
        "ColorMixerFeature",
        "ColorGradePipelineFeature",
      ]
    )
    // Neutral White Balance and Exposure and the disabled Grain are absent.
    #expect(feature.whiteBalance == nil)
    #expect(feature.exposure == nil)
    #expect(feature.grain == nil)
    #expect(feature.cameraLogDecode?.inputColorSpace == inputColorSpace)
    let toneCurve = try #require(feature.toneCurve)
    #expect(ToneCurveFeature.RenderKey(activeCurves: toneCurve.curves) != nil)
    let colorGrade = try #require(feature.colorGrade)
    #expect(
      colorGrade.plan.operations == [
        .encode(.DaVinci.wideGamutIntermediate),
        .decode(.DaVinci.wideGamutIntermediate),
      ]
    )
    #expect(recipe.frame.usesInputColorTransform)
    #expect(recipe.frame.sourceColorManagement == .unmanaged)
    #expect(recipe.frame.outputColorSpace == .rec709)
  }

  @Test
  func inputColorSpacesRemainIndependentAcrossMixedCameraClips() {
    let first = Self.makeClip()
    let second = Self.makeClip(
      inputColorSpace: .Insta360.iLog10BitBT2020
    )

    first.lutInputColorSpace = .Leica.lLogBT2020

    #expect(first.lutInputColorSpace == .Leica.lLogBT2020)
    #expect(
      second.lutInputColorSpace == .Insta360.iLog10BitBT2020
    )
  }

  @Test
  func configuredImportRemainsSelectedForEverySourceInputColorSpace() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let starter = try fixture.importIdentity()
    try library.setColorSpaceContract(
      for: starter.id,
      inputColorSpaceID:
        ColorSpaceDescriptor.DaVinci.wideGamutIntermediate.id,
      outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
    )
    defer {
      try? library.setColorSpaceContract(
        for: starter.id,
        inputColorSpaceID: nil,
        outputColorSpaceID: nil
      )
    }
    let clip = Self.makeClip()
    let otherClip = Self.makeClip(
      inputColorSpace: .Apple.appleLog2WideGamut
    )
    let model = Self.makeModel(
      library: library,
      clips: [clip, otherClip],
      inputConversionMode: .baseLUT,
      selectedBaseLUTID: starter.id
    )

    let inputColorSpaces: [ColorSpaceDescriptor?] =
      [nil]
      + ColorSpaceDescriptor.lutInputOptions.map { Optional($0) }
    for inputColorSpace in inputColorSpaces {
      clip.lutInputColorSpace = inputColorSpace
      model.reconcileSelectedLUTs()

      let recipe = try model.makeRenderRecipe(for: clip)

      #expect(model.selectedBaseLUTID == starter.id)
      #expect(recipe.frame.usesInputColorTransform == false)
      #expect(recipe.frame.lutInputColorSpace == nil)
      #expect(clip.lutInputColorSpace == inputColorSpace)
      #expect(recipe.frame.sourceColorManagement == .unmanaged)
      #expect(recipe.frame.feature.colorGrade?.baseLUT?.id == starter.id)
    }
  }

  @Test
  func exportItemFreezesItsClipSpecificRecipe() throws {
    let inputColorSpace = ColorSpaceDescriptor.Apple.appleLog2WideGamut
    let recipe = FargVideoRenderRecipe(
      feature: FargFrameFeature(),
      motionBlur: .disabled,
      outputColorSpace: .rec709,
      lutInputColorSpace: inputColorSpace
    )
    let source = VideoSource(
      appOwnedURL: URL(filePath: "/tmp/farg-input-recipe.mov")
    )
    let item = VideoExportItemModel(
      item: VideoExportSessionItem(
        id: source.id,
        displayName: "Apple Log 2",
        source: source,
        colorInfo: .sdrRec709,
        recipe: recipe
      ),
      position: 1
    )

    #expect(item.recipe.frame.lutInputColorSpace == inputColorSpace)
    #expect(item.recipe.frame.usesInputColorTransform)
    #expect(item.recipe.frame.sourceColorManagement == .unmanaged)
  }

  @Test
  func batchRecipesFreezeTheSharedToneCurveSnapshot() throws {
    let library = LUTLibrary()
    let firstClip = Self.makeClip()
    let secondClip = Self.makeClip(
      inputColorSpace: .Apple.appleLog2WideGamut
    )
    let model = Self.makeModel(
      library: library,
      clips: [firstClip, secondClip]
    )
    let authoredValue = try Self.makeToneCurveValue()
    model.toneCurve = authoredValue

    let firstRecipe = try model.makeRenderRecipe(for: firstClip)
    let secondRecipe = try model.makeRenderRecipe(for: secondClip)
    model.toneCurve = .neutral
    let updatedRecipe = try model.makeRenderRecipe(for: firstClip)

    let firstFeature = try #require(firstRecipe.frame.feature.toneCurve)
    let secondFeature = try #require(secondRecipe.frame.feature.toneCurve)
    let updatedFeature = try #require(updatedRecipe.frame.feature.toneCurve)
    #expect(ToneCurveFeature.RenderKey(activeCurves: firstFeature.curves) != nil)
    #expect(firstFeature.curves == authoredValue.curves)
    #expect(secondFeature == firstFeature)
    #expect(ToneCurveFeature.RenderKey(activeCurves: updatedFeature.curves) == nil)
    #expect(updatedFeature.curves.isDefault)
  }

  @Test
  func lutPreviewIdentityIncludesInputColorSpace() {
    let recordedRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      lutInputColorSpace: nil
    )
    let logRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      lutInputColorSpace: .Apple.appleLogBT2020
    )
    let directUnmanagedRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      lutInputColorSpace: .Apple.appleLogBT2020,
      unmanagedContractRendering: .directPixelValues
    )
    #expect(recordedRequest != logRequest)
    #expect(logRequest != directUnmanagedRequest)

    let recordedContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      lutInputColorSpace: nil
    )
    let logContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      lutInputColorSpace: .Apple.appleLogBT2020
    )
    #expect(recordedContext != logContext)
  }

  @Test
  func analyticNoLUTPreviewMaterializesRec709() async throws {
    let image = try #require(Self.makeSourceImage())
    let source = LUTPreviewSourceImage(id: "log-no-lut", image: image)
    let result = try await LUTPreviewRenderer().render(
      source: source,
      recipe: nil,
      lutInputColorSpace: .Apple.appleLogBT2020,
      libraryRevision: 0
    )

    #expect(result !== image)
    #expect(result.colorSpace?.name == CGColorSpace.coreMedia709)
    #expect(Self.rgba8CenterPixel(in: result) != Self.rgba8CenterPixel(in: image))
  }

  @Test
  func asRecordedNoLUTPreviewRemainsOriginal() async throws {
    let image = try #require(Self.makeSourceImage())
    let source = LUTPreviewSourceImage(id: "recorded-no-lut", image: image)
    let result = try await LUTPreviewRenderer().render(
      source: source,
      recipe: nil,
      lutInputColorSpace: nil,
      libraryRevision: 0
    )

    #expect(result === image)
  }

  /// Two gray patches in the video-range, high-bit-aligned format used by
  /// the Log camera. The unequal halves also expose a reversed rotation.
  private static func makeCameraLogBuffer(width: Int = 64, height: Int = 36) throws -> CVPixelBuffer {
    var storage: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
    let status = CVPixelBufferCreate(
      nil, width, height, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, attributes, &storage
    )
    let buffer = try #require(storage, "10-bit buffer allocation failed: \(status)")
    try #require(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    for plane in 0..<2 {
      let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, plane))
      let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
      for row in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
        let words = base.advanced(by: row * stride).assumingMemoryBound(to: UInt16.self)
        for x in 0..<width {
          let code: UInt16 = plane == 0 && x < width / 2 ? 320 : 512
          words[x] = code << 6
        }
      }
    }
    return buffer
  }

  private static func makeModel(
    library: LUTLibrary,
    clips: [VideoClip],
    inputConversionMode: ColorGradeInputConversionMode =
      .daVinciWideGamutIntermediate,
    selectedBaseLUTID: LUT.ID? = nil,
    selectedLookLUTID: LUT.ID? = nil
  ) -> EditorViewModel {
    EditorViewModel(
      library: library,
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: clips,
      initialInputConversionMode: inputConversionMode,
      initialSelectedBaseLUTID: selectedBaseLUTID,
      initialSelectedLookLUTID: selectedLookLUTID
    )
  }

  private static func makeClip(
    inputColorSpace: ColorSpaceDescriptor? = nil
  ) -> VideoClip {
    VideoClip(
      source: VideoSource(
        appOwnedURL: FileManager.default.temporaryDirectory
          .appendingPathComponent(UUID().uuidString)
          .appendingPathExtension("mov")
      ),
      displayName: inputColorSpace?.name ?? "As Recorded",
      colorInfo: .sdrRec709,
      lutInputColorSpace: inputColorSpace
    )
  }

  private static func importIdentityLUT(
    into library: LUTLibrary
  ) throws -> LUT {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("cube")
    let contents = """
      TITLE "Input Transform Identity"
      LUT_3D_SIZE 2
      DOMAIN_MIN 0 0 0
      DOMAIN_MAX 1 1 1
      0 0 0
      1 0 0
      0 1 0
      1 1 0
      0 0 1
      1 0 1
      0 1 1
      1 1 1
      """
    try contents.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    return try library.importLUT(from: url, into: .look)
  }

  private static func importConstantLUT(
    value: SIMD3<Double>,
    into library: LUTLibrary
  ) throws -> LUT {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("cube")
    let row = "\(value.x) \(value.y) \(value.z)"
    let contents = """
      TITLE "Unmanaged Delivery Probe"
      LUT_3D_SIZE 2
      DOMAIN_MIN 0 0 0
      DOMAIN_MAX 1 1 1
      \(Array(repeating: row, count: 8).joined(separator: "\n"))
      """
    try contents.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    return try library.importLUT(from: url, into: .look)
  }

  private static func makeToneCurveValue() throws -> IdentifiedToneCurves {
    var redCurve = ToneCurve()
    let pointIndex = redCurve.insertPoint(input: 0.5, output: 0.65)
    _ = try #require(pointIndex)
    return IdentifiedToneCurves(curves: ToneCurveFeature.Curves(red: redCurve))
  }

  /// The type names of a frame feature's present members, in evaluation order.
  private static func memberTypeNames(of feature: FargFrameFeature) -> [String] {
    FeatureTreeNode.nodes(for: feature).map(\.typeName)
  }

  private static func makeSourceImage() -> CGImage? {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard
      let context = CGContext(
        data: nil,
        width: 2,
        height: 2,
        bitsPerComponent: 8,
        bytesPerRow: 2 * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else {
      return nil
    }
    context.setFillColor(
      CGColor(
        colorSpace: colorSpace,
        components: [0.4, 0.4, 0.4, 1]
      )!
    )
    context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
    return context.makeImage()
  }

  /// Reads the uniform preview fixture through one deterministic sRGB sample.
  private static func rgba8CenterPixel(in image: CGImage) -> RGBA8Pixel {
    var bytes = [UInt8](repeating: 0, count: 4)
    bytes.withUnsafeMutableBytes { buffer in
      CIContext().render(
        CIImage(cgImage: image),
        toBitmap: buffer.baseAddress!,
        rowBytes: 4,
        bounds: CGRect(x: 1, y: 1, width: 1, height: 1),
        format: .RGBA8,
        colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
      )
    }
    return RGBA8Pixel(
      red: bytes[0],
      green: bytes[1],
      blue: bytes[2],
      alpha: bytes[3]
    )
  }

  /// Samples stored channel values without interpreting the image's tag.
  private static func unmanagedRGBA8CenterPixel(in image: CGImage) -> RGBA8Pixel {
    var bytes = [UInt8](repeating: 0, count: 4)
    bytes.withUnsafeMutableBytes { buffer in
      CIContext(options: [.workingColorSpace: NSNull()]).render(
        CIImage(cgImage: image, options: [.colorSpace: NSNull()]),
        toBitmap: buffer.baseAddress!,
        rowBytes: 4,
        bounds: CGRect(x: 1, y: 1, width: 1, height: 1),
        format: .RGBA8,
        colorSpace: nil
      )
    }
    return RGBA8Pixel(
      red: bytes[0],
      green: bytes[1],
      blue: bytes[2],
      alpha: bytes[3]
    )
  }

  private struct RGBA8Pixel: Equatable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
    var alpha: UInt8
  }
}

private func expectClose(
  _ actual: Double,
  _ expected: Double,
  tolerance: Double = 1e-8,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  #expect(
    abs(actual - expected) <= tolerance,
    "Expected \(expected), got \(actual)",
    sourceLocation: sourceLocation
  )
}

private func expectClose(
  _ actual: SIMD3<Double>,
  _ expected: SIMD3<Double>,
  tolerance: Double = 1e-8,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  expectClose(actual.x, expected.x, tolerance: tolerance, sourceLocation: sourceLocation)
  expectClose(actual.y, expected.y, tolerance: tolerance, sourceLocation: sourceLocation)
  expectClose(actual.z, expected.z, tolerance: tolerance, sourceLocation: sourceLocation)
}
