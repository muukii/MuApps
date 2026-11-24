//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import PhotoEditor
import SwiftUI

/// The filter presets the editor's strip shows: color looks, then black and
/// white.
///
/// They start as the seven presets Brightroom's demo defines in code
/// (`Dev/Sources/SwiftUIDemo/DemoFilters.swift`), grouped as its macOS editor
/// demo grouped them, under the app's own ids: a preset's id names its look,
/// so it never changes once a preset ships. The app ships no lookup tables.
enum FilterCatalog {

  static let groups: [FilterGroup] = [
    FilterGroup(
      title: String(localized: "C", comment: "The filter strip's tile before the color presets: Color, abbreviated to two or three characters."),
      name: String(localized: "Color", comment: "The filter presets that change the photo's colors: the tooltip of their tile in the filter strip, and what VoiceOver reads for it."),
      color: .gray,
      filters: [
        FilterFeature(
          name: String(localized: "Vivid", comment: "A filter preset that makes colors more saturated."),
          id: "app.muukii.brightroom.preset.vivid",
          effects: [
            AnyImageEffect(SaturationFeature(value: 0.32)),
            AnyImageEffect(ContrastFeature(value: 0.05)),
          ]
        ),
        FilterFeature(
          name: String(localized: "Dramatic", comment: "A filter preset with more contrast, deeper shadows and brighter highlights."),
          id: "app.muukii.brightroom.preset.dramatic",
          effects: [
            AnyImageEffect(ContrastFeature(value: 0.1)),
            AnyImageEffect(ShadowsFeature(value: -0.3)),
            AnyImageEffect(HighlightsFeature(value: 0.25)),
          ]
        ),
        FilterFeature(
          name: String(localized: "Warm", comment: "A filter preset that makes the photo warmer, toward yellow."),
          id: "app.muukii.brightroom.preset.warm",
          effects: [
            AnyImageEffect(WhiteBalanceFeature(temperature: 1200))
          ]
        ),
        FilterFeature(
          name: String(localized: "Cool", comment: "A filter preset that makes the photo cooler, toward blue."),
          id: "app.muukii.brightroom.preset.cool",
          effects: [
            AnyImageEffect(WhiteBalanceFeature(temperature: -1200))
          ]
        ),
        FilterFeature(
          name: String(localized: "Fade", comment: "A filter preset that fades the photo's colors and lowers its contrast."),
          id: "app.muukii.brightroom.preset.fade",
          effects: [
            AnyImageEffect(FadeFeature(intensity: 0.3)),
            AnyImageEffect(ContrastFeature(value: -0.04)),
          ]
        ),
      ]
    ),
    FilterGroup(
      title: String(localized: "BW", comment: "The filter strip's tile before the black-and-white presets: Black & White, abbreviated to two or three characters."),
      name: String(localized: "Black & White", comment: "The black-and-white filter presets: the tooltip of their tile in the filter strip, and what VoiceOver reads for it."),
      color: .white,
      filters: [
        FilterFeature(
          name: String(localized: "Mono", comment: "A filter preset that removes the photo's colors."),
          id: "app.muukii.brightroom.preset.mono",
          effects: [
            AnyImageEffect(SaturationFeature(value: -1))
          ]
        ),
        FilterFeature(
          name: String(localized: "Noir", comment: "A filter preset that removes the photo's colors and adds contrast."),
          id: "app.muukii.brightroom.preset.noir",
          effects: [
            AnyImageEffect(SaturationFeature(value: -1)),
            AnyImageEffect(ContrastFeature(value: 0.14)),
          ]
        ),
      ]
    ),
  ]
}
