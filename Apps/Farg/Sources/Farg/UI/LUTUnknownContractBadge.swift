//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI

/// Displays Färg's compact warning mark for an unresolved LUT color boundary.
///
/// The badge is decorative. Each host view supplies the contract or source
/// status text and its accessibility description so the same visual can fit
/// Editor and Settings without embedding diagnostic policy in the badge.
struct LUTUnknownContractBadge: View {

  var body: some View {
    Image(systemName: "exclamationmark.triangle.fill")
      .font(.caption2)
      .foregroundStyle(.orange)
      .padding(5)
      .background(.ultraThinMaterial, in: Circle())
      .accessibilityHidden(true)
  }
}

#Preview("LUT warning badge") {
  LUTUnknownContractBadge()
    .padding()
}
