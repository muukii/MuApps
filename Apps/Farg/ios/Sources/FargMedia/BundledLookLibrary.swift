//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import Foundation

/// A host's read-only Look collection. Manifest order controls the picker,
/// and stable ids let a selection survive a new app version or a renamed file.
@MainActor
package final class BundledLookLibrary: CameraLookLibrary {
  private struct Entry: Decodable {
    let id: LUT.ID
    let name: String
    let file: String
    let contract: LUTColorSpaceContract
  }

  package let revision: UInt = 0
  package let luts: [LUT]

  private let directory: URL
  private let features: [LUT.ID: ColorCubeFeature]

  package init(bundle: Bundle) {
    let directory = (bundle.resourceURL ?? bundle.bundleURL)
      .appending(path: "Looks", directoryHint: .isDirectory)
    self.directory = directory

    // Only advertise Looks the camera can render. A missing or damaged asset
    // must leave Original, Rec.709 and the other valid choices available.
    var looks: [LUT] = []
    var features: [LUT.ID: ColorCubeFeature] = [:]
    if let data = try? Data(contentsOf: directory.appending(path: "manifest.json")),
      let entries = try? JSONDecoder().decode([Entry].self, from: data)
    {
      for entry in entries {
        let url = directory.appending(path: entry.file)
        guard url.lastPathComponent == entry.file, url.pathExtension == "cube",
          !entry.id.isEmpty, !entry.name.isEmpty, features[entry.id] == nil,
          let digest = try? LUTContentDigest.sha256(of: url),
          digest == entry.contract.contentDigest,
          let feature = try? LUT.Format.cube.loadFeature(url: url, id: entry.id, name: entry.name)
        else { continue }

        let look = LUT(
          id: entry.id,
          name: entry.name,
          format: .cube,
          dimension: feature.dimension,
          storedFileName: entry.file,
          collection: .look,
          contentDigest: digest,
          colorSpaceContract: entry.contract
        )
        guard case .ready = look.colorSpaceContractStatus else { continue }
        looks.append(look)
        features[entry.id] = feature
      }
    }
    self.luts = looks
    self.features = features
  }

  package func resolveURL(_ lut: LUT) -> URL {
    directory.appending(path: lut.storedFileName)
  }

  package func feature(for lut: LUT) throws -> ColorCubeFeature {
    guard let feature = features[lut.id] else { throw CameraLookLibraryError.missingLUT }
    return feature
  }
}
