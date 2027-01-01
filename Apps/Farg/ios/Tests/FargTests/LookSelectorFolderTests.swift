import Testing

@testable import Farg
@testable import FargMedia

@Suite("Look selector hierarchy")
@MainActor
struct LookSelectorFolderTests {

  private let day = LookSelectorFolder(
    id: "film:Day",
    name: "Day",
    folders: [],
    luts: [.stub("warm"), .stub("pastel")]
  )

  private var film: LookSelectorFolder {
    LookSelectorFolder(id: "film", name: "Film Pack", folders: [day], luts: [.stub("classic")])
  }

  private var root: LookSelectorFolder {
    LookSelectorFolder(
      id: LookSelectorFolder.rootID,
      name: "Look",
      folders: [film],
      luts: [.stub("imported")]
    )
  }

  @Test
  func opensAtTheSelectedLUTsFolder() {
    let navigation = LookSelectorNavigation()

    #expect(names(navigation, selected: "warm") == ["Look", "Film Pack", "Day"])
    #expect(names(navigation, selected: "imported") == ["Look"])
    #expect(names(navigation, selected: nil) == ["Look"])
    #expect(names(navigation, selected: "deleted") == ["Look"])
  }

  @Test
  func anOpenedFolderWinsOverTheSelectedLUT() {
    let navigation = LookSelectorNavigation(path: ["film"])

    #expect(names(navigation, selected: "warm") == ["Look", "Film Pack"])
  }

  @Test
  func aRemovedFolderFallsBackToItsNearestParent() {
    let navigation = LookSelectorNavigation(path: ["film", "film:Gone", "film:Gone/Deep"])

    #expect(names(navigation, selected: nil) == ["Look", "Film Pack"])
  }

  @Test
  func expandedSectionsCoverTheCurrentFolderAndEverythingBelow() {
    #expect(root.expandedSections.map(\.title) == ["Imported", "Film Pack", "Film Pack / Day"])
    #expect(film.expandedSections.map(\.title) == ["Film Pack", "Film Pack / Day"])
    #expect(day.expandedSections.map { $0.luts.map(\.id) } == [["warm", "pastel"]])
  }

  @Test
  func everySectionLeadsToItsOwnFolder() {
    let destinations = root.expandedSections.map { section in
      root.levels(at: section.path).map(\.name)
    }

    #expect(destinations == [["Look"], ["Look", "Film Pack"], ["Look", "Film Pack", "Day"]])
  }

  @Test
  func collapsingLandsInTheSelectedLUTsFolder() {
    var navigation = LookSelectorNavigation(path: [], isExpanded: true)
    navigation.collapse(selectedLUTID: "warm")

    #expect(navigation.isExpanded == false)
    #expect(names(navigation, selected: "warm") == ["Look", "Film Pack", "Day"])
  }

  @Test
  func collapsingWithoutALookStaysInTheCurrentFolder() {
    var navigation = LookSelectorNavigation(path: ["film"], isExpanded: true)
    navigation.collapse(selectedLUTID: nil)

    #expect(names(navigation, selected: nil) == ["Look", "Film Pack"])
  }

  @Test
  func aSelectedLUTMovedToBaseStaysVisible() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let lut = try fixture.importIdentity(into: .base)

    let selected = LookSelectorFolder(library: fixture.library, selectedLUTID: lut.id)
    let unselected = LookSelectorFolder(library: fixture.library, selectedLUTID: nil)

    #expect(selected.luts.map(\.id) == [lut.id])
    #expect(unselected.isEmpty)
  }

  private func names(_ navigation: LookSelectorNavigation, selected: LUT.ID?) -> [String] {
    navigation.levels(in: root, selectedLUTID: selected).map(\.name)
  }
}

extension LUT {
  fileprivate static func stub(_ id: String) -> LUT {
    LUT(id: id, name: id, format: .cube, dimension: 2, storedFileName: "\(id).cube")
  }
}
