//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import Foundation

/// One level of the Look hierarchy: the root, a linked folder, or a directory
/// inside it.
struct LookSelectorFolder: Identifiable, Hashable {

  let id: String
  let name: String
  let folders: [Self]
  let luts: [LUT]

  /// LUTs in this folder and every folder below it.
  var allLUTs: [LUT] {
    luts + folders.flatMap(\.allLUTs)
  }

  var isEmpty: Bool {
    luts.isEmpty && folders.isEmpty
  }

  /// Folder IDs that lead from this folder to the one that holds the LUT.
  /// Empty when the LUT is directly in this folder.
  func path(toLUT lutID: LUT.ID) -> [String]? {
    if luts.contains(where: { $0.id == lutID }) {
      return []
    }
    for folder in folders {
      if let remainder = folder.path(toLUT: lutID) {
        return [folder.id] + remainder
      }
    }
    return nil
  }

  /// This folder followed by each folder on the path.
  ///
  /// Stops at the first folder that no longer exists, so a linked folder that
  /// changes in Files leaves the user at its nearest surviving parent.
  func levels(at path: [String]) -> [Self] {
    guard
      let nextID = path.first,
      let next = folders.first(where: { $0.id == nextID })
    else {
      return [self]
    }
    return [self] + next.levels(at: Array(path.dropFirst()))
  }

  /// The LUTs of this folder and of every folder below it, one section each.
  func sections(title: String, path: [String] = []) -> [LookSelectorSection] {
    let own =
      luts.isEmpty
      ? [] : [LookSelectorSection(id: id, title: title, path: path, luts: luts)]
    return own
      + folders.flatMap {
        $0.sections(title: "\(title) / \($0.name)", path: path + [$0.id])
      }
  }
}

/// A titled run of LUTs in the expanded list.
struct LookSelectorSection: Identifiable, Hashable {
  let id: String
  let title: String
  /// Folder IDs from the listed folder to this section's. Empty for its own.
  let path: [String]
  let luts: [LUT]
}

/// Where the user is in the Look hierarchy.
struct LookSelectorNavigation: Equatable {

  /// The folder the user opened, or `nil` to stay with the selected LUT.
  var path: [String]?
  /// Whether the list covers the current folder and everything below it.
  var isExpanded = false

  /// The levels on screen, from the root to the current folder.
  func levels(
    in root: LookSelectorFolder,
    selectedLUTID: LUT.ID?
  ) -> [LookSelectorFolder] {
    root.levels(at: path ?? selectedLUTID.flatMap(root.path(toLUT:)) ?? [])
  }

  /// Closes the list at the selected LUT's folder. Without a selected LUT the
  /// user stays in the folder they were looking at.
  mutating func collapse(selectedLUTID: LUT.ID?) {
    if selectedLUTID != nil {
      path = nil
    }
    isExpanded = false
  }
}

// MARK: - Library

extension LookSelectorFolder {

  static let rootID = "look"

  /// Builds the hierarchy from the library's Look collection.
  init(library: LUTLibrary, selectedLUTID: LUT.ID?) {
    var imports = library.importedLUTs(in: .look)
    if let selectedLUTID,
      let selected = library.lut(id: selectedLUTID),
      selected.collection != .look
    {
      // Moving a LUT to Base must not hide it while the grade still uses it.
      imports.insert(selected, at: 0)
    }
    self.init(
      id: Self.rootID,
      name: "Look",
      folders: library.linkedFolderCollections(in: .look).map { collection in
        Self(
          id: collection.id,
          name: collection.name,
          folders: collection.folders.map(Self.init(node:)),
          luts: collection.luts
        )
      },
      luts: imports
    )
  }

  private init(node: LUTFolderNode) {
    self.init(
      id: node.id,
      name: node.name,
      folders: node.folders.map(Self.init(node:)),
      luts: node.luts
    )
  }

  /// Sections for the expanded list when this folder is the current level.
  var expandedSections: [LookSelectorSection] {
    guard id == Self.rootID else {
      return sections(title: name)
    }
    let imported =
      luts.isEmpty
      ? [] : [LookSelectorSection(id: id, title: "Imported", path: [], luts: luts)]
    return imported + folders.flatMap { $0.sections(title: $0.name, path: [$0.id]) }
  }
}
