import BrightroomParametric
import SwiftUI
import Testing

@testable import PhotoEditor

/// The filter groups the window gives the editor, as the filter strip shows
/// them.
struct FilterGroupTests {

  private static func preset(_ id: String) -> FilterFeature {
    FilterFeature(name: id.capitalized, id: id, effects: [])
  }

  @Test func `The strip shows the groups that have presets, in order, and their presets in order`() {
    let blackAndWhite = FilterGroup(
      title: "BW",
      name: "Black & White",
      color: .white,
      filters: [Self.preset("mono"), Self.preset("noir")]
    )
    let looks = FilterGroup(title: "LUT", name: "Looks", color: .orange, filters: [Self.preset("film")])
    let groups = [
      FilterGroup(title: "C", name: "Color", color: .gray, filters: []),
      blackAndWhite,
      looks,
    ]

    #expect(groups.stripGroups == [blackAndWhite, looks])
    #expect(groups.stripGroups.flatMap(\.filters).map(\.id) == ["mono", "noir", "film"])
  }

  @Test func `Without presets the strip shows no group`() {
    #expect([FilterGroup]().stripGroups.isEmpty)
    #expect([FilterGroup(title: "BW", name: "Black & White", color: .white, filters: [])].stripGroups.isEmpty)
  }

  @Test func `The groups have filters when any group holds one`() {
    var groups: [FilterGroup] = []
    #expect(groups.hasFilters == false)

    groups = [FilterGroup(title: "C", name: "Color", color: .gray, filters: [])]
    #expect(groups.hasFilters == false)

    groups.append(FilterGroup(title: "BW", name: "Black & White", color: .white, filters: [Self.preset("mono")]))
    #expect(groups.hasFilters)
  }

  @Test func `Filter groups compare by value`() {
    let group = FilterGroup(title: "BW", name: "Black & White", color: .white, filters: [Self.preset("mono")])

    #expect(FilterGroup(title: "BW", name: "Black & White", color: .white, filters: [Self.preset("mono")]) == group)

    var retitled = group
    retitled.title = "M"
    #expect(retitled != group)

    var renamed = group
    renamed.name = "Monochrome"
    #expect(renamed != group)

    var recolored = group
    recolored.color = .black
    #expect(recolored != group)

    var emptied = group
    emptied.filters = []
    #expect(emptied != group)
  }
}
