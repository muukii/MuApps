//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics
import CoreImage
import Foundation

/// Selects the deliberately unmanaged boundary for an Unmanaged LUT thumbnail.
nonisolated enum LUTPreviewUnmanagedContractRendering: Hashable, Sendable {

  /// Preserves the Editor's source-aware linear-adjustment behavior.
  case editorCompatibility

  /// Evaluates the cube against the source's untagged stored pixel values.
  case directPixelValues
}

/// The exact color boundary evaluated by the still-preview renderer.
nonisolated enum LUTPreviewRenderMode: Hashable, Sendable {

  /// An Unmanaged contract rendered through one explicit numeric behavior.
  case unmanaged(LUTPreviewUnmanagedContractRendering)

  /// A complete contract rendered through its declared Input and Output.
  case colorManaged(ResolvedLUTColorSpaceContract)
}

/// The file-backed, lightweight input needed to render one LUT thumbnail.
struct LUTPreviewRecipe: Sendable {

  var lut: LUT
  var lutID: String
  var name: String
  var format: LUT.Format
  var fileURL: URL
  /// Confirmed color management or one explicit Unmanaged inspection boundary.
  var renderMode: LUTPreviewRenderMode
}

/// The fixed color-grade recipe used by Base and Look candidate thumbnails.
nonisolated struct LUTPreviewColorGradeRecipe: Hashable, Sendable {

  /// The same pure boundary plan consumed by Preview and Export.
  let plan: ColorGradePipelinePlan

  /// File-backed payload for the active Base operation.
  let baseRecipe: LUTPreviewRecipe?

  /// File-backed payload for the active Look operation.
  let lookRecipe: LUTPreviewRecipe?

  static func == (
    lhs: LUTPreviewColorGradeRecipe,
    rhs: LUTPreviewColorGradeRecipe
  ) -> Bool {
    lhs.plan == rhs.plan
      && lhs.baseRecipe?.fileURL == rhs.baseRecipe?.fileURL
      && lhs.lookRecipe?.fileURL == rhs.lookRecipe?.fileURL
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(plan)
    hasher.combine(baseRecipe?.fileURL)
    hasher.combine(lookRecipe?.fileURL)
  }
}

/// Holds a decoded LUT as an object suitable for actor-owned `NSCache` storage.
private final class LUTPreviewFeatureCacheEntry {

  let feature: ColorCubeFeature

  nonisolated init(feature: ColorCubeFeature) {
    self.feature = feature
  }
}

/// Render-significant values used to coalesce and cache one LUT still.
private nonisolated struct LUTPreviewRenderKey: Hashable, Sendable {

  let sourceID: String
  let itemKey: String
  let libraryRevision: UInt
  let whiteBalanceTemperature: Double
  let whiteBalanceTint: Double
  let exposureEV: Double
  let toneCurveIdentity: ToneCurveRenderIdentity?
  let colorMixerIdentity: ColorMixerRenderIdentity?
  let lutInputColorSpace: ColorSpaceDescriptor?
  let lutRenderMode: LUTPreviewRenderMode?
  let colorGradeRecipe: LUTPreviewColorGradeRecipe?
}

/// Bridges the value-semantic render key to `NSCache`'s object-key contract.
private nonisolated final class LUTPreviewRenderCacheKey: NSObject {

  let value: LUTPreviewRenderKey

  init(_ value: LUTPreviewRenderKey) {
    self.value = value
  }

  override var hash: Int { value.hashValue }

  override func isEqual(_ object: Any?) -> Bool {
    guard let other = object as? LUTPreviewRenderCacheKey else { return false }
    return value == other.value
  }
}

/// Coordinates concurrent still-preview rendering and its thumbnail cache.
///
/// The actor serializes cache and in-flight request bookkeeping only. LUT
/// decoding and image rendering run independently on the concurrent executor.
actor LUTPreviewRenderer {

  static let shared = LUTPreviewRenderer()

  enum RenderError: LocalizedError {
    case failedToCreateImage

    var errorDescription: String? {
      "Färg could not render this LUT preview."
    }
  }

  private let imageCache = NSCache<LUTPreviewRenderCacheKey, CGImage>()
  private let featureCache = NSCache<NSString, LUTPreviewFeatureCacheEntry>()
  private var renderingTasks: [LUTPreviewRenderKey: Task<CGImage, any Error>] = [:]
  private var featureLoadingTasks: [String: Task<ColorCubeFeature, any Error>] = [:]

  init() {
    imageCache.countLimit = 160
    imageCache.totalCostLimit = 96 * 1_024 * 1_024
    featureCache.countLimit = 32
    featureCache.totalCostLimit = 64 * 1_024 * 1_024
  }

  /// Returns cached or newly rendered source interpretation, adjustments, and
  /// optional LUT processing.
  func render(
    source: LUTPreviewSourceImage,
    recipe: LUTPreviewRecipe?,
    colorGradeRecipe: LUTPreviewColorGradeRecipe? = nil,
    whiteBalance: WhiteBalanceAdjustment = .neutral,
    exposure: ExposureAdjustment = .neutral,
    toneCurve: ToneCurveEditorValue = .neutral,
    colorMixer: ColorMixerAdjustment = .neutral,
    lutInputColorSpace: ColorSpaceDescriptor? = nil,
    libraryRevision: UInt
  ) async throws -> CGImage {
    let toneCurveIdentity = ToneCurveRenderIdentity(activeValue: toneCurve)
    guard
      recipe != nil
        || colorGradeRecipe?.plan.isActive == true
        || whiteBalance.isNeutral == false
        || exposure.isNeutral == false
        || toneCurveIdentity != nil
        || colorMixer.isNeutral == false
        || lutInputColorSpace?.cameraLogSpecification != nil
    else {
      return source.image
    }
    let itemKey: String
    if let colorGradeRecipe {
      itemKey = "grade:\(colorGradeRecipe.hashValue)"
    } else {
      itemKey = recipe.map { "lut:\($0.lutID)" } ?? "original"
    }
    let key = LUTPreviewRenderKey(
      sourceID: source.id,
      itemKey: itemKey,
      libraryRevision: libraryRevision,
      whiteBalanceTemperature: whiteBalance.temperature,
      whiteBalanceTint: whiteBalance.tint,
      exposureEV: exposure.ev,
      toneCurveIdentity: toneCurveIdentity,
      colorMixerIdentity: ColorMixerRenderIdentity(
        activeAdjustment: colorMixer,
        algorithm: .oklch
      ),
      lutInputColorSpace: lutInputColorSpace,
      lutRenderMode: recipe?.renderMode,
      colorGradeRecipe: colorGradeRecipe
    )
    let cacheKey = LUTPreviewRenderCacheKey(key)
    if let cached = imageCache.object(forKey: cacheKey) {
      return cached
    }
    if let renderingTask = renderingTasks[key] {
      return try await renderingTask.value
    }

    let renderingTask = Task { @concurrent [self] in
      let lutFeature: ColorCubeFeature?
      if let recipe {
        lutFeature = try await feature(
          for: recipe,
          libraryRevision: libraryRevision
        )
      } else {
        lutFeature = nil
      }
      let baseFeature: ColorCubeFeature?
      if let baseRecipe = colorGradeRecipe?.baseRecipe {
        baseFeature = try await feature(
          for: baseRecipe,
          libraryRevision: libraryRevision
        )
      } else {
        baseFeature = nil
      }
      let lookFeature: ColorCubeFeature?
      if let lookRecipe = colorGradeRecipe?.lookRecipe {
        lookFeature = try await feature(
          for: lookRecipe,
          libraryRevision: libraryRevision
        )
      } else {
        lookFeature = nil
      }
      return try Self.makeImage(
        source: source,
        singleRecipe: recipe,
        singleFeature: lutFeature,
        colorGradePlan: colorGradeRecipe?.plan,
        baseFeature: baseFeature,
        lookFeature: lookFeature,
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        colorMixer: colorMixer,
        lutInputColorSpace: lutInputColorSpace
      )
    }
    renderingTasks[key] = renderingTask

    do {
      let image = try await renderingTask.value
      imageCache.setObject(
        image,
        forKey: cacheKey,
        cost: image.bytesPerRow * image.height
      )
      renderingTasks.removeValue(forKey: key)
      return image
    } catch {
      renderingTasks.removeValue(forKey: key)
      throw error
    }
  }

  /// Returns one decoded LUT, coalescing cache misses across source images.
  private func feature(
    for recipe: LUTPreviewRecipe,
    libraryRevision: UInt
  ) async throws -> ColorCubeFeature {
    let key = "\(recipe.lutID)|\(libraryRevision)"
    if let cached = featureCache.object(forKey: key as NSString) {
      return cached.feature
    }
    if let loadingTask = featureLoadingTasks[key] {
      return try await loadingTask.value
    }

    let loadingTask = Task { @concurrent in
      try Self.makeFeature(recipe: recipe)
    }
    featureLoadingTasks[key] = loadingTask

    do {
      let feature = try await loadingTask.value
      featureCache.setObject(
        LUTPreviewFeatureCacheEntry(feature: feature),
        forKey: key as NSString,
        cost: feature.cubeData.count
      )
      featureLoadingTasks.removeValue(forKey: key)
      return feature
    } catch {
      featureLoadingTasks.removeValue(forKey: key)
      throw error
    }
  }

  /// Decodes one file-backed LUT without retaining temporary parser objects.
  private nonisolated static func makeFeature(
    recipe: LUTPreviewRecipe
  ) throws -> ColorCubeFeature {
    try autoreleasepool {
      switch recipe.format {
      case .cube:
        return try ColorCubeFeature(
          contentsOfCubeFile: recipe.fileURL,
          id: FeatureID(rawValue: recipe.lutID),
          name: recipe.name,
          amount: 1
        )
      case .image:
        return try ColorCubeFeature(
          cubeImageAt: recipe.fileURL,
          id: FeatureID(rawValue: recipe.lutID),
          name: recipe.name,
          amount: 1
        )
      }
    }
  }

  /// Materializes one result from already-decoded LUT data.
  private nonisolated static func makeImage(
    source: LUTPreviewSourceImage,
    singleRecipe: LUTPreviewRecipe?,
    singleFeature: ColorCubeFeature?,
    colorGradePlan: ColorGradePipelinePlan?,
    baseFeature: ColorCubeFeature?,
    lookFeature: ColorCubeFeature?,
    whiteBalance: WhiteBalanceAdjustment,
    exposure: ExposureAdjustment,
    toneCurve: ToneCurveEditorValue,
    colorMixer: ColorMixerAdjustment,
    lutInputColorSpace: ColorSpaceDescriptor?
  ) throws -> CGImage {
    try autoreleasepool {
      let usesDirectPixelValues: Bool = {
        guard let singleRecipe else { return false }
        switch singleRecipe.renderMode {
        case .unmanaged(let rendering):
          switch rendering {
          case .editorCompatibility:
            return false
          case .directPixelValues:
            return true
          }
        case .colorManaged:
          return false
        }
      }()
      let usesBaseLUTSourceValues: Bool = {
        guard let colorGradePlan else { return false }
        return colorGradePlan.inputConversionMode == .baseLUT
      }()
      let usesSourceInputTransform =
        usesDirectPixelValues == false
        && usesBaseLUTSourceValues == false
        && lutInputColorSpace?.cameraLogSpecification != nil
      var features: [MainFeature] = []
      if usesSourceInputTransform, let lutInputColorSpace {
        features.append(
          .effect(
            CameraLogDecodeFeature(inputColorSpace: lutInputColorSpace)
          )
        )
      }
      features.append(.effect(whiteBalance.feature))
      features.append(.effect(exposure.feature))
      features.append(
        .effect(ToneCurveFeature(id: FeatureID(rawValue: "farg.tone-curve"), value: toneCurve)))
      features.append(
        .effect(
          ColorMixerFeature(
            id: FeatureID(rawValue: "farg.color-mixer"),
            adjustment: colorMixer,
            algorithm: .oklch
          )))
      if let colorGradePlan, colorGradePlan.isActive {
        features.append(
          .effect(
            ColorGradePipelineFeature(
              plan: colorGradePlan,
              baseLUT: baseFeature,
              lookLUT: lookFeature
            )
          )
        )
      } else if let singleRecipe, let singleFeature {
        if usesDirectPixelValues {
          features.append(.effect(singleFeature))
        } else {
          let plan = try ColorGradePipelinePlan(
            inputConversionMode: .baseLUT,
            baseLUT: singleRecipe.lut,
            lookLUT: nil
          )
          features.append(
            .effect(
              ColorGradePipelineFeature(
                plan: plan,
                baseLUT: singleFeature,
                lookLUT: nil
              )
            )
          )
        }
      }
      let document = EditingDocument(
        mainTree: MainTree(features: features)
      )
      let sourceImage =
        usesSourceInputTransform || usesDirectPixelValues
          || usesBaseLUTSourceValues
        ? CIImage(
          cgImage: source.image,
          options: [.colorSpace: NSNull()]
        )
        : CIImage(cgImage: source.image)
      let output = try ParametricImageRenderer().makeImage(
        from: sourceImage,
        document: document
      )
      let requiresRec709Delivery =
        usesSourceInputTransform || singleFeature != nil
        || colorGradePlan?.isActive == true
      let destinationColorSpace =
        requiresRec709Delivery
        ? FargVideoOutputColorSpace.rec709.coreMediaDeliveryColorSpace
        : source.image.colorSpace
          ?? CGColorSpace(name: CGColorSpace.sRGB)!
      let deliveryMode: ColorGradePipelineDeliveryMode = {
        if let colorGradePlan {
          return colorGradePlan.deliveryMode
        }
        guard let singleRecipe else { return .colorManaged }
        switch singleRecipe.renderMode {
        case .unmanaged:
          return .unmanagedNumeric
        case .colorManaged:
          return .colorManaged
        }
      }()
      let deliveryOutput = try FargCIContext.prepareForMaterialization(
        output,
        deliveryMode: deliveryMode,
        destinationColorSpace: destinationColorSpace
      )
      guard
        let rendered = FargCIContext.shared.createCGImage(
          deliveryOutput,
          from: deliveryOutput.extent,
          format: .RGBA8,
          colorSpace: destinationColorSpace,
          deferred: false
        )
      else {
        throw RenderError.failedToCreateImage
      }
      return rendered
    }
  }
}
