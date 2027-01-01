//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CryptoKit
import Foundation

/// Computes the stable content identity used by LUT color-space contracts.
///
/// Hashes cover the original file bytes, not parsed cube values. This makes a
/// linked-folder replacement detectable even when its path and LUT identity
/// remain stable, while a metadata-only File Provider change can preserve the
/// user's contract when the copied bytes are identical.
package nonisolated enum LUTContentDigest {

  /// Returns a lowercase SHA-256 hexadecimal digest for one file.
  package static func sha256(of url: URL) throws -> String {
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    return SHA256.hash(data: data)
      .map { String(format: "%02x", $0) }
      .joined()
  }
}
