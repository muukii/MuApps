//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreImage
import Foundation

/// Applies one perceptual Color Mixer adjustment in a single Metal pass.
nonisolated enum ColorMixerRenderer {

  /// Returns the same image instance when all eight bands are neutral.
  static func apply(to image: CIImage, adjustment: ColorMixerAdjustment) throws -> CIImage {
    guard let plan = ColorMixerRenderPlan(adjustment: adjustment) else { return image }
    return try apply(to: image, plan: plan)
  }

  /// Applies an already packed render plan without gamut clipping.
  static func apply(to image: CIImage, plan: ColorMixerRenderPlan) throws -> CIImage {
    let kernel = try ColorMixerKernelStore.kernel()
    guard
      let output = kernel.apply(
        extent: image.extent,
        roiCallback: { _, rect in rect },
        arguments: [
          image,
          vector(plan.hue0), vector(plan.hue1),
          vector(plan.saturation0), vector(plan.saturation1),
          vector(plan.luminance0), vector(plan.luminance1),
        ]
      )
    else {
      throw ColorMixerRendererError.cannotApplyKernel
    }
    return output.cropped(to: image.extent)
  }

  private static func vector(_ value: SIMD4<Float>) -> CIVector {
    CIVector(x: CGFloat(value.x), y: CGFloat(value.y), z: CGFloat(value.z), w: CGFloat(value.w))
  }
}

/// Errors raised while loading or evaluating Farg's Color Mixer kernel.
nonisolated enum ColorMixerRendererError: LocalizedError {
  case missingKernelLibrary
  case cannotLoadKernel(String)
  case cannotApplyKernel

  var errorDescription: String? {
    switch self {
    case .missingKernelLibrary: "Farg couldn't find its compiled Color Mixer Metal library."
    case .cannotLoadKernel(let error): "Farg couldn't load its Color Mixer kernel: \(error)"
    case .cannotApplyKernel: "Farg couldn't render the Color Mixer."
    }
  }
}

private nonisolated enum ColorMixerKernelStore {
  static func kernel() throws -> CIKernel {
    switch loadedKernel {
    case .success(let kernel): kernel
    case .failure(let error): throw error
    }
  }

  private static let loadedKernel: Result<CIKernel, ColorMixerRendererError> = {
    guard
      let url = Bundle.main.url(forResource: "default", withExtension: "metallib"),
      let data = try? Data(contentsOf: url)
    else { return .failure(.missingKernelLibrary) }
    do {
      return .success(try CIKernel(functionName: "fargColorMixer", fromMetalLibraryData: data))
    } catch {
      return .failure(.cannotLoadKernel(String(describing: error)))
    }
  }()
}
