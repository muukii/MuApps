//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AppIntents
import Foundation

/// Supplies render-ready LUTs as labeled String values in Shortcuts.
///
/// The parameter persists only `LUT.id`; the custom item presentation keeps
/// implementation identifiers out of the picker while avoiding an AppEntity
/// lifecycle for a value that never leaves this action. Unknown, stale, and
/// unsupported contracts stay in Farg's library but cannot enter a Shortcut
/// render because this noninteractive path cannot present Editor diagnostics.
/// A supported non-Rec.709 Output remains available and identifies its final
/// conversion in the picker subtitle.
nonisolated struct LUTIntentOptionsProvider: DynamicOptionsProvider {

  func results() async throws -> IntentItemCollection<String> {
    let items = await MainActor.run {
      LUTLibrary().luts.compactMap { lut -> IntentItem<String>? in
        guard let contract = lut.resolvedColorSpaceContract else { return nil }
        let format = lut.format == .cube ? "Cube" : "Image"
        let subtitle =
          contract.requiresFinalRec709Transform
          ? "\(format) • \(lut.dimension)³ • \(contract.outputColorSpace.name) → Rec.709"
          : "\(format) • \(lut.dimension)³"
        return IntentItem(
          lut.id,
          title: "\(lut.name)",
          subtitle: "\(subtitle)"
        )
      }
    }

    return IntentItemCollection(
      sections: [
        IntentItemSection(items: items)
      ]
    )
  }
}
