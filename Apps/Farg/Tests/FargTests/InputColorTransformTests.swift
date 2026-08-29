import BrightroomParametric
import CoreGraphics
import CoreImage
import FargMotionBlur
import Foundation
import Testing
import ToneCurveCore

@testable import Farg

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
        profile: .leicaLLogRec2020
      ),
      0
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.138,
        profile: .leicaLLogRec2020
      ),
      0.006
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.435313904044,
        profile: .leicaLLogRec2020
      ),
      0.18
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        1,
        profile: .leicaLLogRec2020
      ),
      23.300931406664585
    )

    expectClose(
      InputColorTransformReference.decodeChannel(
        0.09055934,
        profile: .insta360ILog10Bit
      ),
      0
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.154402,
        profile: .insta360ILog10Bit
      ),
      0.011048551979189218,
      tolerance: 1e-12
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.422003339715,
        profile: .insta360ILog10Bit
      ),
      0.18
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        1,
        profile: .insta360ILog10Bit
      ),
      22.0000984415578
    )

    for profile in [LUTInputColorProfile.appleLog, .appleLog2] {
      expectClose(
        InputColorTransformReference.decodeChannel(0, profile: profile),
        -0.05641088
      )
      expectClose(
        InputColorTransformReference.decodeChannel(
          0.20855531595464202,
          profile: profile
        ),
        0.009999999562404,
        tolerance: 1e-12
      )
      expectClose(
        InputColorTransformReference.decodeChannel(
          0.488272458527,
          profile: profile
        ),
        0.18
      )
      expectClose(
        InputColorTransformReference.decodeChannel(1, profile: profile),
        12.000002102816
      )
    }

    // ARRI LogC3 and DJI both assign the exact cut value to the linear branch.
    // Fixed values from the published rounded coefficients guard that equality
    // separately from the otherwise near-continuous logarithmic branch.
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.149657834105,
        profile: .arriLogC3EI800
      ),
      0.010591,
      tolerance: 1e-12
    )
    expectClose(
      InputColorTransformReference.decodeChannel(
        0.14,
        profile: .djiDLogZenmuseX9
      ),
      0.007817427385892,
      tolerance: 1e-12
    )
  }

  @Test
  func publishedMiddleGrayReferencesCoverEveryAnalyticProfile() {
    let logC3Profiles: [LUTInputColorProfile] = [
      .arriLogC3EI160,
      .arriLogC3EI200,
      .arriLogC3EI250,
      .arriLogC3EI320,
      .arriLogC3EI400,
      .arriLogC3EI500,
      .arriLogC3EI640,
      .arriLogC3EI800,
      .arriLogC3EI1000,
      .arriLogC3EI1280,
      .arriLogC3EI1600,
    ]
    let references:
      [(
        profiles: [LUTInputColorProfile],
        encoded: Double,
        tolerance: Double
      )] = [
        ([.appleLog, .appleLog2], 0.488272458527, 1e-8),
        (logC3Profiles, 400.0 / 1023, 1e-6),
        ([.arriLogC4], 0.2783958365, 1e-8),
        ([.blackmagicFilmGen5], 0.383561643835616, 1e-8),
        ([.canonLogBT709, .canonLogCinemaGamut], 351.0 / 1023, 0.001),
        (
          [.canonLog2BT709, .canonLog2BT2020, .canonLog2CinemaGamut],
          407.0 / 1023,
          0.001
        ),
        (
          [.canonLog3BT709, .canonLog3BT2020, .canonLog3CinemaGamut],
          351.0 / 1023,
          0.001
        ),
        ([.djiDLogZenmuseX9], 408.0 / 1023, 0.0002),
        ([.fujifilmFLog], 470.0 / 1023, 0.0002),
        ([.fujifilmFLog2, .fujifilmFLog2C], 400.0 / 1023, 0.000002),
        ([.goProGPLog2], 0.541601097159814, 1e-8),
        ([.insta360ILog10Bit], 0.422003339715, 1e-8),
        ([.leicaLLogRec2020], 0.435313904044, 1e-8),
        ([.nikonNLog], 372.032 / 1023, 1e-6),
        ([.panasonicVLog], 433.0 / 1023, 0.0002),
        ([.redLog3G10], 1.0 / 3, 1e-6),
        ([.sonySLog3SGamut3, .sonySLog3SGamut3Cine], 420.0 / 1023, 1e-8),
      ]

    var coveredProfiles: Set<LUTInputColorProfile> = []
    for reference in references {
      for profile in reference.profiles {
        #expect(
          coveredProfiles.insert(profile).inserted,
          "Duplicate middle-gray reference for \(profile.rawValue)"
        )
        expectClose(
          InputColorTransformReference.decodeChannel(
            reference.encoded,
            profile: profile
          ),
          0.18,
          tolerance: reference.tolerance
        )
      }
    }

    let analyticProfiles = Set(
      LUTInputColorProfile.allCases.filter(\.hasAnalyticTransform)
    )
    #expect(coveredProfiles == analyticProfiles)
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
      expectClose(
        InputColorTransformReference.encodeDaVinciIntermediateChannel(vector.linear),
        vector.expected,
        tolerance: vector.tolerance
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
        profile: LUTInputColorProfile,
        encoded: SIMD3<Double>,
        expected: SIMD3<Double>
      )] = [
        (
          .leicaLLogRec2020,
          SIMD3(0.631797439630, 0.435313904044, 0.214988442286),
          bt2020Expected
        ),
        (
          .insta360ILog10Bit,
          SIMD3(0.625202222335, 0.422003339715, 0.197502192991),
          bt2020Expected
        ),
        (
          .appleLog,
          SIMD3(0.694552983055, 0.488272458527, 0.259322730164),
          bt2020Expected
        ),
        (
          .appleLog2,
          SIMD3(0.694552983055, 0.488272458527, 0.259322730164),
          appleWideGamutExpected
        ),
      ]

    for vector in vectors {
      let linearP3 = InputColorTransformReference.decodeToLinearDisplayP3(
        vector.encoded,
        profile: vector.profile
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
        profile: LUTInputColorProfile,
        expectedLinearP3: SIMD3<Double>
      )] = [
        (
          .canonLogBT709,
          SIMD3(0.336267774055729, 0.186306897781682, 0.064878109117074)
        ),
        (
          .arriLogC3EI800,
          SIMD3(0.445059488940531, 0.210769908208042, 0.035562523974078)
        ),
        (
          .arriLogC4,
          SIMD3(0.484001940894738, 0.171550130613105, 0.044747289586780)
        ),
        (
          .blackmagicFilmGen5,
          SIMD3(0.433037527918816, 0.206727293441217, 0.023404851252803)
        ),
        (
          .canonLogCinemaGamut,
          SIMD3(0.493851256167086, 0.191791066557344, 0.011457986336405)
        ),
        (
          .djiDLogZenmuseX9,
          SIMD3(0.454001056043373, 0.202601163585591, 0.027422894547766)
        ),
        (
          .fujifilmFLog2C,
          SIMD3(0.511494671517468, 0.169109676301661, 0.044852752244122)
        ),
        (
          .panasonicVLog,
          SIMD3(0.471562209737082, 0.177704436747836, 0.041053233451599)
        ),
        (
          .redLog3G10,
          SIMD3(0.499867393135092, 0.200639749938844, -0.024188259841518)
        ),
        (
          .sonySLog3SGamut3,
          SIMD3(0.480468046571493, 0.181620341110924, 0.041918396602519)
        ),
        (
          .sonySLog3SGamut3Cine,
          SIMD3(0.443025258304969, 0.187935644239244, 0.030765827537119)
        ),
      ]

    for vector in vectors {
      let specification = try #require(
        vector.profile.cameraLogSpecification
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
      profile: .appleLog2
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
  func metalKernelsMatchTheIndependentlyVerifiedCPUReference() throws {
    let encoded = SIMD3(0.625202222335, 0.422003339715, 0.197502192991)
    for profile in LUTInputColorProfile.allCases where profile.hasAnalyticTransform {
      let source = Self.makeUnmanagedImage(encoded)
      let decoded = try InputColorTransformRenderer.decodeCameraLog(
        source,
        profile: profile
      )
      let output = try InputColorTransformRenderer.encodeDaVinciIntermediate(
        decoded
      )
      let actual = Self.sample(output)
      let expected = InputColorTransformReference.encodeDaVinciIntermediate(
        InputColorTransformReference.decodeToLinearDisplayP3(
          encoded,
          profile: profile
        )
      )

      expectClose(actual, expected, tolerance: 0.002)
      #expect(output.extent == source.extent)
    }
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
      id: FeatureID(rawValue: "rec709-output-probe"),
      name: "Rec.709 Output Probe",
      identifier: "rec709-output-probe",
      amount: 1,
      dimension: 2,
      cubeData: cubeData
    )
    let feature = DaVinciIntermediateLUTFeature(lut: lut, amount: 1)
    let source = Self.makeUnmanagedImage(SIMD3(repeating: 0.18))

    let output = try feature.apply(
      to: source,
      context: FeatureEvaluationContext()
    )
    let actual = Self.sample(
      output,
      colorSpace: FargLUTOutputColorSpace.rec709.coreMediaDeliveryColorSpace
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
  func officialProfileLabelsStayExplicit() {
    let labels = LUTInputColorProfile.allCases.map {
      String(localized: $0.title)
    }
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
  func manufacturerSectionsContainEveryAnalyticProfileExactlyOnce() {
    let groupedProfiles = LUTInputColorProfile.Manufacturer.allCases.flatMap(
      \.profiles
    )
    let analyticProfiles = LUTInputColorProfile.allCases.filter(
      \.hasAnalyticTransform
    )

    #expect(LUTInputColorProfile.allCases.count == 36)
    #expect(LUTInputColorProfile.asRecorded.manufacturer == nil)
    #expect(groupedProfiles.count == Set(groupedProfiles).count)
    #expect(Set(groupedProfiles) == Set(analyticProfiles))
  }

  @Test
  func asRecordedOrdersAdjustmentsDirectLUTAndGrain() throws {
    let library = LUTLibrary()
    let lut = try #require(library.luts.first)
    let clip = Self.makeClip(profile: .asRecorded)
    let model = Self.makeModel(
      library: library,
      clips: [clip],
      selectedLUTID: lut.id
    )
    model.toneCurve = try Self.makeToneCurveValue()

    let recipe = try model.makeRenderRecipe(for: clip)
    let features = recipe.document.mainTree.features

    #expect(features.count == 5)
    #expect(effect(at: 0, in: features) is TemperatureFeature)
    #expect(effect(at: 1, in: features) is ExposureFeature)
    let toneCurve = effect(at: 2, in: features) as? FargToneCurveFeature
    #expect(toneCurve?.isEnabled == true)
    #expect(effect(at: 3, in: features) is ColorCubeFeature)
    #expect(effect(at: 4, in: features) is FilmGrainFeature)
    #expect(recipe.usesInputColorTransform == false)
    #expect(recipe.sourceColorManagement == .automatic)
  }

  @Test
  func analyticProfileOrdersDecodeAdjustCurveIntermediateLUTAndGrain() throws {
    let library = LUTLibrary()
    let importedLUT = try Self.importIdentityLUT(into: library)
    defer { try? library.delete(importedLUT) }
    let clip = Self.makeClip(profile: .appleLog2)
    let model = Self.makeModel(
      library: library,
      clips: [clip],
      selectedLUTID: importedLUT.id
    )
    model.amount = 0.75
    model.toneCurve = try Self.makeToneCurveValue()

    let recipe = try model.makeRenderRecipe(for: clip)
    let features = recipe.document.mainTree.features

    #expect(features.count == 6)
    let decode = effect(at: 0, in: features) as? CameraLogDecodeFeature
    #expect(decode?.profile == .appleLog2)
    #expect(effect(at: 1, in: features) is TemperatureFeature)
    #expect(effect(at: 2, in: features) is ExposureFeature)
    let toneCurve = effect(at: 3, in: features) as? FargToneCurveFeature
    #expect(toneCurve?.isEnabled == true)
    let transformedLUT =
      effect(at: 4, in: features)
      as? DaVinciIntermediateLUTFeature
    #expect(transformedLUT?.amount == 0.75)
    #expect(transformedLUT?.lut.amount == 1)
    #expect(effect(at: 5, in: features) is FilmGrainFeature)
    #expect(recipe.usesInputColorTransform)
    #expect(recipe.sourceColorManagement == .unmanaged)
    #expect(recipe.lutOutputColorSpace == .rec709)
  }

  @Test
  func analyticProfileIsInertWithoutAnActiveLUT() throws {
    let library = LUTLibrary()
    let clip = Self.makeClip(profile: .appleLog)
    let model = Self.makeModel(library: library, clips: [clip])
    model.toneCurve = try Self.makeToneCurveValue()

    let recipe = try model.makeRenderRecipe(for: clip)
    let features = recipe.document.mainTree.features

    #expect(features.count == 4)
    #expect(effect(at: 0, in: features) is TemperatureFeature)
    #expect(effect(at: 1, in: features) is ExposureFeature)
    let toneCurve = effect(at: 2, in: features) as? FargToneCurveFeature
    #expect(toneCurve?.isEnabled == true)
    #expect(effect(at: 3, in: features) is FilmGrainFeature)
    #expect(
      features.allSatisfy { feature in
        guard case .effect(let effect) = feature else { return false }
        return effect is CameraLogDecodeFeature == false
          && effect is DaVinciIntermediateLUTFeature == false
      })
    #expect(recipe.usesInputColorTransform == false)
    #expect(recipe.sourceColorManagement == .automatic)
    #expect(recipe.lutOutputColorSpace == nil)
  }

  @Test
  func profilesRemainIndependentAcrossMixedCameraClips() {
    let first = Self.makeClip(profile: .asRecorded)
    let second = Self.makeClip(profile: .insta360ILog10Bit)

    first.lutInputColorProfile = .leicaLLogRec2020

    #expect(first.lutInputColorProfile == .leicaLLogRec2020)
    #expect(second.lutInputColorProfile == .insta360ILog10Bit)
  }

  @Test
  func bundledStarterRemainsSelectedForEveryInputProfile() throws {
    let library = LUTLibrary()
    let starter = try #require(
      library.luts.first { $0.name == "AppleLog1 Example" }
    )
    let clip = Self.makeClip(profile: .asRecorded)
    let otherClip = Self.makeClip(profile: .appleLog2)
    let model = Self.makeModel(
      library: library,
      clips: [clip, otherClip],
      selectedLUTID: starter.id
    )

    for profile in LUTInputColorProfile.allCases {
      clip.lutInputColorProfile = profile
      model.reconcileSelectedLUT()

      let recipe = try model.makeRenderRecipe(for: clip)
      let features = recipe.document.mainTree.features

      #expect(model.selectedLUTID == starter.id)
      #expect(recipe.usesInputColorTransform == profile.hasAnalyticTransform)
      if profile.hasAnalyticTransform {
        let transformedLUT =
          effect(at: 4, in: features)
          as? DaVinciIntermediateLUTFeature
        #expect(transformedLUT?.lut.identifier == starter.id)
      } else {
        let directLUT = effect(at: 3, in: features) as? ColorCubeFeature
        #expect(directLUT?.identifier == starter.id)
      }
    }
  }

  @Test
  func exportItemFreezesItsClipSpecificRecipe() throws {
    let profile = LUTInputColorProfile.appleLog2
    let recipe = FargVideoRenderRecipe(
      document: EditingDocument(),
      motionBlur: .disabled,
      lutOutputColorSpace: .rec709,
      lutInputColorProfile: profile,
      usesInputColorTransform: true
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

    #expect(item.recipe.lutInputColorProfile == profile)
    #expect(item.recipe.usesInputColorTransform)
    #expect(item.recipe.sourceColorManagement == .unmanaged)
  }

  @Test
  func batchRecipesFreezeTheSharedToneCurveSnapshot() throws {
    let library = LUTLibrary()
    let firstClip = Self.makeClip(profile: .asRecorded)
    let secondClip = Self.makeClip(profile: .appleLog2)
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

    let firstFeature = try #require(
      Self.toneCurveFeature(in: firstRecipe.document.mainTree.features)
    )
    let secondFeature = try #require(
      Self.toneCurveFeature(in: secondRecipe.document.mainTree.features)
    )
    let updatedFeature = try #require(
      Self.toneCurveFeature(in: updatedRecipe.document.mainTree.features)
    )
    #expect(firstFeature.isEnabled)
    #expect(firstFeature.value == authoredValue)
    #expect(secondFeature == firstFeature)
    #expect(updatedFeature.isEnabled == false)
    #expect(updatedFeature.value.isNeutral)
  }

  @Test
  func lutPreviewIdentityIncludesInputProfile() {
    let recordedRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      lutInputColorProfile: .asRecorded
    )
    let logRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      lutInputColorProfile: .appleLog
    )
    #expect(recordedRequest != logRequest)

    let recordedContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      lutInputColorProfile: .asRecorded
    )
    let logContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      lutInputColorProfile: .appleLog
    )
    #expect(recordedContext != logContext)
  }

  @Test
  func noLUTPreviewRemainsOriginalForAnAnalyticProfile() async throws {
    let image = try #require(Self.makeSourceImage())
    let source = LUTPreviewSourceImage(id: "log-no-lut", image: image)
    let result = try await LUTPreviewRenderer().render(
      source: source,
      recipe: nil,
      lutInputColorProfile: .appleLog,
      libraryRevision: 0
    )

    #expect(result === image)
  }

  private static func makeModel(
    library: LUTLibrary,
    clips: [VideoClip],
    selectedLUTID: LUT.ID? = nil
  ) -> EditorViewModel {
    EditorViewModel(
      library: library,
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: clips,
      initialSelectedLUTID: selectedLUTID
    )
  }

  private static func makeClip(
    profile: LUTInputColorProfile
  ) -> VideoClip {
    VideoClip(
      source: VideoSource(
        appOwnedURL: FileManager.default.temporaryDirectory
          .appendingPathComponent(UUID().uuidString)
          .appendingPathExtension("mov")
      ),
      displayName: String(localized: profile.title),
      colorInfo: .sdrRec709,
      lutInputColorProfile: profile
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
    return try library.importLUT(from: url)
  }

  private static func makeToneCurveValue() throws -> ToneCurveEditorValue {
    var redCurve = ToneCurve()
    let pointID = redCurve.insertPoint(input: 0.5, output: 0.65)
    _ = try #require(pointID)
    return ToneCurveEditorValue(red: redCurve)
  }

  private static func toneCurveFeature(
    in features: [MainFeature]
  ) -> FargToneCurveFeature? {
    for feature in features {
      guard case .effect(let effect) = feature else { continue }
      if let toneCurve = effect as? FargToneCurveFeature {
        return toneCurve
      }
    }
    return nil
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

  private func effect(
    at index: Int,
    in features: [MainFeature]
  ) -> (any ImageEffectFeatureType)? {
    guard case .effect(let effect) = features[index] else { return nil }
    return effect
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
