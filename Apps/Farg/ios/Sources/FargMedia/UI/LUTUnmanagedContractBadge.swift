//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI

/// Displays Farg's compact warning mark for an Unmanaged LUT handoff.
///
/// The badge is decorative. Each host supplies its own boundary status text
/// and accessibility description so this visual contains no diagnostic policy.
package struct LUTUnmanagedContractBadge: View {

  package init() {}

  package var body: some View {
    Image(systemName: "exclamationmark.triangle.fill")
      .font(.caption2)
      .foregroundStyle(.orange)
      .padding(5)
      .background(.ultraThinMaterial, in: Circle())
      .accessibilityHidden(true)
  }
}

#Preview("LUT unmanaged badge") {
  LUTUnmanagedContractBadge()
    .padding()
}
