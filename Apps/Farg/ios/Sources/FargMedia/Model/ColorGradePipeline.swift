//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// The input-preparation strategy selected before Farg's Look LUT.
///
/// The interactive Editor exposes DaVinci Intermediate and Base LUT as its two
/// mutually exclusive strategies. ``noConversion`` remains available to
/// preserve existing App Intent recipes that explicitly request a bypass.
package nonisolated enum ColorGradeInputConversionMode: String, CaseIterable, Codable,
  Identifiable, Sendable
{
  /// Keeps adjusted linear Display-P3 values until a managed LUT Input asks
  /// for a specific encoding.
  case noConversion

  /// Uses the selected Video Input as a CST input and encodes its linear result
  /// as DaVinci Wide Gamut / Intermediate before Look.
  case daVinciWideGamutIntermediate

  /// Sends the source's unmanaged numeric values directly to the selected Base
  /// LUT instead of evaluating the Video Input CST.
  case baseLUT

  package var id: Self { self }

  package var title: String {
    switch self {
    case .noConversion:
      return "No Conversion"
    case .daVinciWideGamutIntermediate:
      return "DaVinci Wide Gamut / Intermediate"
    case .baseLUT:
      return "Base LUT"
    }
  }
}

/// One of the two fixed LUT positions in Farg's color-grade pipeline.
package nonisolated enum ColorGradeLUTRole: String, CaseIterable, Hashable, Codable,
  Sendable
{
  /// The technical or foundational LUT selected by the Base input strategy.
  case base

  /// The creative LUT evaluated after the selected Input strategy.
  case look

  package var title: String {
    switch self {
    case .base:
      return "Base LUT"
    case .look:
      return "Look LUT"
    }
  }
}

/// A named location used to explain a color-space pipeline handoff.
package nonisolated enum ColorGradePipelineEndpoint: Hashable, Sendable {
  /// The source video's recorded numeric channel values.
  case source

  /// Pixels in Farg's extended-linear Display-P3 working space.
  case adjustments

  /// The explicit DaVinci Wide Gamut / Intermediate conversion.
  case daVinciWideGamutIntermediate

  /// One boundary of a fixed LUT role.
  case lut(role: ColorGradeLUTRole, boundary: LUTBoundary)

  /// Farg's SDR Rec.709 delivery boundary.
  case rec709Delivery

  /// The side of a LUT referenced by a pipeline endpoint.
  package nonisolated enum LUTBoundary: Hashable, Sendable {
    case input
    case output
  }

  package var title: String {
    switch self {
    case .source:
      return "Source"
    case .adjustments:
      return "Linear Working Image"
    case .daVinciWideGamutIntermediate:
      return "DaVinci Wide Gamut / Intermediate"
    case .lut(let role, let boundary):
      switch boundary {
      case .input:
        return "\(role.title) Input"
      case .output:
        return "\(role.title) Output"
      }
    case .rec709Delivery:
      return "Rec.709 Delivery"
    }
  }
}

/// A deterministic transform or cube evaluation executed by the renderer.
package nonisolated enum ColorGradePipelineOperation: Hashable, Sendable {
  /// Encodes linear Display-P3 into the named managed color space.
  case encode(ColorSpaceDescriptor)

  /// Decodes the named managed color space back to linear Display-P3.
  case decode(ColorSpaceDescriptor)

  /// Evaluates the materialized LUT assigned to the fixed role.
  case applyLUT(ColorGradeLUTRole)
}

/// An ordered disclosure emitted while compiling the color-grade pipeline.
package nonisolated enum ColorGradePipelineDiagnostic: Hashable, Sendable {
  /// Numeric values cross a handoff whose source or destination is Unmanaged.
  case unmanagedHandoff(
    from: ColorGradePipelineEndpoint,
    to: ColorGradePipelineEndpoint
  )

  /// Adjacent managed boundaries differ and therefore bridge through linear P3.
  case managedBridge(
    from: ColorSpaceDescriptor,
    to: ColorSpaceDescriptor,
    fromEndpoint: ColorGradePipelineEndpoint,
    toEndpoint: ColorGradePipelineEndpoint
  )

  /// A final managed value is decoded before the Rec.709 delivery transform.
  case managedOutputToDelivery(
    colorSpace: ColorSpaceDescriptor,
    from: ColorGradePipelineEndpoint
  )

  /// A final Unmanaged value is written directly at the tagged delivery edge.
  case unmanagedOutputToDelivery(from: ColorGradePipelineEndpoint)
}

/// Controls how the compiled grade is materialized at Farg's delivery edge.
package nonisolated enum ColorGradePipelineDeliveryMode: Hashable, Sendable {
  /// The grade finishes in linear Display-P3 and Core Image color-matches it
  /// into the selected output color space.
  case colorManaged

  /// The final LUT output is Unmanaged numeric RGB. Its channel values are
  /// written unchanged while the output container still receives Farg's
  /// explicit delivery metadata.
  case unmanagedNumeric
}

/// A pure, fixed-shape color-grade plan shared by Preview, Export, thumbnails,
/// and App Intents.
///
/// DaVinci Intermediate starts from the CST's linear Display-P3 result. Base
/// LUT instead starts at the source's unmanaged numeric boundary. The plan
/// records every explicit encode/decode and LUT evaluation so all consumers
/// preserve identical boundary behavior and diagnostics.
package nonisolated struct ColorGradePipelinePlan: Hashable, Sendable {

  /// A compatibility plan with no explicit conversion, Base, or Look.
  package static let inactive = try! ColorGradePipelinePlan(
    inputConversionMode: .noConversion,
    baseLUT: nil,
    lookLUT: nil
  )

  /// The user-selected conversion immediately before the fixed LUT roles.
  package let inputConversionMode: ColorGradeInputConversionMode

  /// The active Base LUT, present only in Base LUT conversion mode.
  package let baseLUT: LUT?

  /// The optional creative Look LUT.
  package let lookLUT: LUT?

  /// The exact ordered renderer operations.
  package let operations: [ColorGradePipelineOperation]

  /// Ordered color-space disclosures corresponding to the compiled path.
  package let diagnostics: [ColorGradePipelineDiagnostic]

  /// The materialization policy implied by the final effective LUT boundary.
  package let deliveryMode: ColorGradePipelineDeliveryMode

  /// Whether the plan changes pixels or explicitly converts their encoding.
  package var isActive: Bool { operations.isEmpty == false }

  package init(
    inputConversionMode: ColorGradeInputConversionMode,
    baseLUT: LUT?,
    lookLUT: LUT?
  ) throws {
    let effectiveBaseLUT: LUT?
    switch inputConversionMode {
    case .baseLUT:
      effectiveBaseLUT = baseLUT
    case .noConversion, .daVinciWideGamutIntermediate:
      effectiveBaseLUT = nil
    }
    self.inputConversionMode = inputConversionMode
    self.baseLUT = effectiveBaseLUT
    self.lookLUT = lookLUT

    // The session retains its hidden selection separately. A render plan
    // contains only effective stages, so inactive metadata cannot block it.
    let baseStage = try Self.stage(for: effectiveBaseLUT, role: .base)
    let lookStage = try Self.stage(for: lookLUT, role: .look)
    var compiler: Compiler

    switch inputConversionMode {
    case .noConversion:
      compiler = Compiler(boundary: .linearDisplayP3)
    case .daVinciWideGamutIntermediate:
      compiler = Compiler(boundary: .linearDisplayP3)
      let colorSpace = ColorSpaceDescriptor.DaVinci.wideGamutIntermediate
      compiler.operations.append(.encode(colorSpace))
      compiler.boundary = .managed(
        colorSpace,
        endpoint: .daVinciWideGamutIntermediate
      )
    case .baseLUT:
      // Base LUT is the alternative to CST, so its first cube sees source code
      // values rather than a hidden managed conversion into its contract.
      compiler = Compiler(boundary: .unmanaged(endpoint: .source))
      if let baseStage {
        compiler.append(baseStage)
      }
    }

    if let lookStage {
      compiler.append(lookStage)
    }
    let deliveryMode = compiler.finishForDelivery()
    self.operations = compiler.operations
    self.diagnostics = compiler.diagnostics
    self.deliveryMode = deliveryMode
  }

  private struct Stage {
    let role: ColorGradeLUTRole
    let contract: ResolvedLUTColorSpaceContract
  }

  private static func stage(
    for lut: LUT?,
    role: ColorGradeLUTRole
  ) throws -> Stage? {
    guard let lut else { return nil }
    let contract: ResolvedLUTColorSpaceContract
    switch lut.editorRenderMode {
    case .unmanaged:
      contract = ResolvedLUTColorSpaceContract(
        inputColorSpace: nil,
        outputColorSpace: nil
      )
    case .colorManaged(let resolved):
      contract = resolved
    case nil:
      throw ColorGradePipelinePlanError.lutContractNotReady(lut.name)
    }
    return Stage(role: role, contract: contract)
  }

  private struct Compiler {
    var boundary: Boundary
    var operations: [ColorGradePipelineOperation] = []
    var diagnostics: [ColorGradePipelineDiagnostic] = []

    mutating func append(_ stage: Stage) {
      let inputEndpoint = ColorGradePipelineEndpoint.lut(
        role: stage.role,
        boundary: .input
      )
      transition(
        to: stage.contract.inputColorSpace,
        endpoint: inputEndpoint
      )
      operations.append(.applyLUT(stage.role))
      let outputEndpoint = ColorGradePipelineEndpoint.lut(
        role: stage.role,
        boundary: .output
      )
      if let outputColorSpace = stage.contract.outputColorSpace {
        boundary = .managed(
          outputColorSpace,
          endpoint: outputEndpoint
        )
      } else {
        boundary = .unmanaged(endpoint: outputEndpoint)
      }
    }

    mutating func finishForDelivery() -> ColorGradePipelineDeliveryMode {
      switch boundary {
      case .linearDisplayP3:
        return .colorManaged
      case .managed(let colorSpace, let endpoint):
        operations.append(.decode(colorSpace))
        if colorSpace != .Standard.rec709Gamma24 {
          diagnostics.append(
            .managedOutputToDelivery(
              colorSpace: colorSpace,
              from: endpoint
            )
          )
        }
        return .colorManaged
      case .unmanaged(let endpoint):
        diagnostics.append(.unmanagedOutputToDelivery(from: endpoint))
        return .unmanagedNumeric
      }
    }

    private mutating func transition(
      to inputColorSpace: ColorSpaceDescriptor?,
      endpoint: ColorGradePipelineEndpoint
    ) {
      switch (boundary, inputColorSpace) {
      case (.linearDisplayP3, .some(let inputColorSpace)):
        operations.append(.encode(inputColorSpace))
      case (.linearDisplayP3, .none):
        diagnostics.append(
          .unmanagedHandoff(from: .adjustments, to: endpoint)
        )
      case (
        .managed(let outputColorSpace, _),
        .some(let inputColorSpace)
      ) where outputColorSpace == inputColorSpace:
        break
      case (
        .managed(let outputColorSpace, let outputEndpoint),
        .some(let inputColorSpace)
      ):
        operations.append(.decode(outputColorSpace))
        operations.append(.encode(inputColorSpace))
        diagnostics.append(
          .managedBridge(
            from: outputColorSpace,
            to: inputColorSpace,
            fromEndpoint: outputEndpoint,
            toEndpoint: endpoint
          )
        )
      case (.managed(_, let outputEndpoint), .none):
        diagnostics.append(
          .unmanagedHandoff(from: outputEndpoint, to: endpoint)
        )
      case (.unmanaged(let outputEndpoint), _):
        diagnostics.append(
          .unmanagedHandoff(from: outputEndpoint, to: endpoint)
        )
      }
    }
  }

  private enum Boundary {
    case linearDisplayP3
    case managed(
      ColorSpaceDescriptor,
      endpoint: ColorGradePipelineEndpoint
    )
    case unmanaged(endpoint: ColorGradePipelineEndpoint)
  }
}

/// A failure that prevents a selected LUT from entering a render plan.
package nonisolated enum ColorGradePipelinePlanError: LocalizedError, Equatable,
  Sendable
{
  /// The LUT has stale or unsupported managed boundary metadata.
  case lutContractNotReady(String)

  package var errorDescription: String? {
    switch self {
    case .lutContractNotReady(let name):
      return "Review the managed Input and Output for \(name) before rendering it."
    }
  }
}
