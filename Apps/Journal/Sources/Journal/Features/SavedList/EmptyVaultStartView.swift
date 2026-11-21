import MuColor
import SwiftUI

/// Entry points into the existing composer, never prefilled or persisted content.
enum EmptyVaultEntryStart: Sendable {
  case text
  case photo
  case todo
}

/// A quiet starting page rather than an error-like empty-list message.
struct EmptyVaultStartView: View {

  /// Omitted while the composer owns authored content or is busy, so choosing
  /// a starter can never replace a restored draft or an in-flight import.
  let onStartEntry: (@MainActor @Sendable (EmptyVaultEntryStart) -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: 28) {
      VStack(alignment: .leading, spacing: 12) {
        Image(systemName: "square.and.pencil")
          .font(.title2)
          .foregroundStyle(.tint)
          .accessibilityHidden(true)

        Text("Make room for today.")
          .font(.system(.largeTitle, design: .serif, weight: .semibold))
          .accessibilityAddTraits(.isHeader)

        Text("A thought, a moment, a small plan. Start anywhere.")
          .font(.body)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }

      if let onStartEntry {
        VStack(spacing: 10) {
          starter(
            title: "Write a thought",
            subtitle: "A detail worth remembering",
            symbol: "text.alignleft",
            action: { onStartEntry(.text) }
          )
          starter(
            title: "Add a photo",
            subtitle: "A moment in your own frame",
            symbol: "photo",
            action: { onStartEntry(.photo) }
          )
          starter(
            title: "Make a Todo",
            subtitle: "One small next step",
            symbol: "checkmark.circle",
            action: { onStartEntry(.todo) }
          )
        }
      }
    }
    .frame(maxWidth: 480, alignment: .leading)
    .padding(.horizontal, 24)
    .padding(.vertical, 40)
    .frame(maxWidth: .infinity, alignment: .top)
  }

  private func starter(
    title: LocalizedStringKey,
    subtitle: LocalizedStringKey,
    symbol: String,
    action: @escaping @MainActor @Sendable () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(alignment: .top, spacing: 14) {
        Image(systemName: symbol)
          .font(.title3)
          .foregroundStyle(.tint)
          .frame(width: 24)
          .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 4) {
          Text(title)
            .font(.headline)
          Text(subtitle)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)

        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.tertiary)
          .padding(.top, 4)
          .accessibilityHidden(true)
      }
      .padding(18)
      .frame(minHeight: 64, alignment: .leading)
      .background(.appSecondaryContainer, in: .rect(cornerRadius: 18))
      .foregroundStyle(.appOnSecondaryContainer)
      .contentShape(.rect(cornerRadius: 18))
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
  }
}

#Preview("Empty Vault — Start Here") {
  PrimaryContainer(accentColor: .default) {
    ScrollView {
      EmptyVaultStartView(onStartEntry: { _ in })
    }
    .background(.appPrimaryContainer)
  }
}

#Preview("Empty Vault — Before") {
  PrimaryContainer(accentColor: .default) {
    ScrollView {
      ContentUnavailableView("No Entries", systemImage: "book.closed")
        .containerRelativeFrame(.vertical)
    }
    .background(.appPrimaryContainer)
  }
}

#Preview("Empty Vault — Existing Draft") {
  PrimaryContainer(accentColor: .default) {
    ScrollView {
      EmptyVaultStartView(onStartEntry: nil)
    }
    .background(.appPrimaryContainer)
  }
}
