import AppUIComponents
import Foundation
import JournalVault
import MuColor
import SwiftUI
import TypedIdentifier

private struct SavedListMutationDisabledKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {

  /// Whether Home row mutations are temporarily disabled by another action.
  var savedListMutationDisabled: Bool {
    get { self[SavedListMutationDisabledKey.self] }
    set { self[SavedListMutationDisabledKey.self] = newValue }
  }
}

/// Shared spacing for trees rendered on Home.
struct VaultSavedEntryTreeMetrics {
  static let descendantMarkerGutter: CGFloat = 16
  static let nodeSpacing: CGFloat = 2
}

/// Recursively renders one live `CardEdge` placement and its active children.
///
/// The view intentionally emits the matching row and child `ForEach` as
/// siblings instead of wrapping each node in a nested `VStack`. A filtered
/// ancestor therefore contributes no card while its descendants retain their
/// semantic depth and participate in the surrounding Home `LazyVStack`.
struct VaultSavedEntryTreeRows: View {

  let namespace: Namespace.ID
  let edge: JournalVault.CardEdge
  let store: VaultContentStore
  let cardCreatorIdentities: [JournalVault.Card.TypedID: SavedListCardCreatorIdentity]
  let authorDirectory: SavedListEntryAuthorDirectory
  let depth: Int
  let selectedContentKind: JournalVault.Card.Kind?
  let ancestorEdgeIDs: Set<JournalVault.CardEdge.TypedID>
  let replyTargetEdgeID: JournalVault.CardEdge.TypedID?
  let onReply: @MainActor (JournalVault.Card) -> Void
  let onShare: @MainActor (JournalVault.CardEdge, JournalVault.Card) -> Void
  let onEdit: @MainActor (JournalVault.Card) -> Void
  let onRequestDelete: @MainActor (JournalVault.CardEdge, JournalVault.Card) -> Void
  let onToggleTodoCompletion: @MainActor (JournalVault.Card) -> Void

  @Environment(\.savedListMutationDisabled)
  private var isMutationDisabled

  var body: some View {
    if let card = edge.card,
      edge.deletedAt == nil,
      selectedContentKind == nil || card.kind == selectedContentKind
    {
      row(for: card)
    }

    ForEach(children, id: \.typedID) { child in
      VaultSavedEntryTreeRows(
        namespace: namespace,
        edge: child,
        store: store,
        cardCreatorIdentities: cardCreatorIdentities,
        authorDirectory: authorDirectory,
        depth: depth + 1,
        selectedContentKind: selectedContentKind,
        ancestorEdgeIDs: ancestorEdgeIDs.union([edge.typedID]),
        replyTargetEdgeID: replyTargetEdgeID,
        onReply: onReply,
        onShare: onShare,
        onEdit: onEdit,
        onRequestDelete: onRequestDelete,
        onToggleTodoCompletion: onToggleTodoCompletion
      )
    }
  }

  /// Active, resolved children in authored order with a path-local cycle guard.
  private var children: [JournalVault.CardEdge] {
    VaultSavedListTreeTraversal.orderedActiveChildren(
      of: edge,
      pathEdgeIDs: ancestorEdgeIDs.union([edge.typedID])
    )
  }

  @ViewBuilder
  private func row(for card: JournalVault.Card) -> some View {
    let cell = VaultSavedEntryTreeCell(
      namespace: namespace,
      edgeID: edge.typedID,
      depth: depth,
      card: card,
      store: store,
      author: SavedListEntryAuthor(
        creatorIdentity: cardCreatorIdentities[card.typedID] ?? .localPending,
        directory: authorDirectory
      ),
      isMutationDisabled: isMutationDisabled,
      isReplyTarget: edge.typedID == replyTargetEdgeID,
      onReply: { onReply(card) },
      onShare: { onShare(edge, card) },
      onEdit: { onEdit(card) },
      onRequestDelete: { onRequestDelete(edge, card) },
      onToggleTodoCompletion: { onToggleTodoCompletion(card) }
    )

    if depth == 0 {
      cell.preference(
        key: SavedListRenderedEdgeIDsPreferenceKey.self,
        value: [edge.typedID]
      )
    } else {
      cell
        .id(edge.typedID)
        .preference(
          key: SavedListRenderedEdgeIDsPreferenceKey.self,
          value: [edge.typedID]
        )
    }
  }
}

private struct NestingContainer<Content: View>: View {

  let depth: Int
  let content: Content
  @State private var offsetX: CGFloat = 0

  init(
    depth: Int,
    @ViewBuilder content: () -> Content
  ) {
    self.depth = depth
    self.content = content()
  }

  var body: some View {
    content
      .offset(x: offsetX)
      .onGeometryChange(for: CGFloat.self) { [depth] proxy in

        Self.horizontalOffset(
          depth: depth,
          minY: proxy.frame(in: .scrollView).minY
        )

      } action: { newValue in

        offsetX = newValue
      }
  }

  /// 行がスクロール上端へ近づくにつれて、ネストのインデントを解消する。
  private nonisolated static func horizontalOffset(
    depth: Int,
    minY: CGFloat
  ) -> CGFloat {
    let maximumOffset = CGFloat(depth) * 16

    let fullyIndentedY: CGFloat = 400
    let flattenedY: CGFloat = 200

    let remaining =
      (minY - flattenedY) / (fullyIndentedY - flattenedY)
    let clampedRemaining = min(max(remaining, 0), 1)

    return maximumOffset * clampedRemaining
  }
}

struct VaultSavedEntryRow: View {

  let content: EntryContent
  let isMutationDisabled: Bool
  let onReply: @MainActor () -> Void
  let onShare: @MainActor () -> Void
  let onEdit: @MainActor () -> Void
  let onRequestDelete: @MainActor () -> Void
  let onToggleTodoCompletion: @MainActor () -> Void

  var body: some View {
    EntryContentView(
      content: content,
      style: .cell,
      interaction: .interactive(isEnabled: isMutationDisabled == false) {
        action in
        switch action {
        case .toggleTodoCompletion:
          onToggleTodoCompletion()
        }
      }
    )
    .frame(maxWidth: .infinity, alignment: .leading)
    .foregroundStyle(.appOnSecondaryContainer)
    .contentShape(.rect)
    .contextMenu {
      Button {
        onReply()
      } label: {
        Label("Reply", systemImage: "arrowshape.turn.up.left")
      }

      if JournalFeatureFlags.isSavedEntryExportEnabled {
        Button {
          onShare()
        } label: {
          Label("Share", systemImage: "square.and.arrow.up")
        }
      }

      Button {
        onEdit()
      } label: {
        Label("Edit", systemImage: "square.and.pencil")
      }
      .disabled(
        isMutationDisabled || content.kind == .file || content.kind == .unknown
      )

      Button(role: .destructive) {
        onRequestDelete()
      } label: {
        Label("Delete", systemImage: "trash")
      }
      .disabled(isMutationDisabled)
    }
    .accessibilityAction(
      named: Text(
        "Reply",
        comment:
          "Accessibility action that selects this entry as a Reply parent."
      )
    ) {
      onReply()
    }
  }

}

/// Existing saved-entry card presentation within its proposed tree width.
///
/// Descendants reserve one marker gutter while the capsule count communicates
/// their semantic depth without progressively narrowing deeply nested cards.
struct VaultSavedEntryTreeCell: View {

  let namespace: Namespace.ID
  let edgeID: JournalVault.CardEdge.TypedID
  let depth: Int
  let card: JournalVault.Card
  let store: VaultContentStore
  let author: SavedListEntryAuthor
  let isMutationDisabled: Bool
  let isReplyTarget: Bool
  let onReply: @MainActor () -> Void
  let onShare: @MainActor () -> Void
  let onEdit: @MainActor () -> Void
  let onRequestDelete: @MainActor () -> Void
  let onToggleTodoCompletion: @MainActor () -> Void

  var body: some View {
    let content = EntryContent(card: card, store: store)

    VStack(spacing: 1) {
      SwipeCell {

        VaultSavedEntryRow(
          content: content,
          isMutationDisabled: isMutationDisabled,
          onReply: onReply,
          onShare: onShare,
          onEdit: onEdit,
          onRequestDelete: onRequestDelete,
          onToggleTodoCompletion: onToggleTodoCompletion
        )
        .background(.appSecondaryContainer)
        .clipShape(.rect(cornerRadius: 24))
        .matchedGeometryEffect(id: edgeID, in: namespace, isSource: true)
        .anchorPreference(
          key: CreationReplyConnectorAnchorPreferenceKey.self,
          value: .bounds
        ) { anchor in
          if isReplyTarget {
            [.target: anchor]
          } else {
            [:]
          }
        }
        .overlay {
          if isReplyTarget {
            CreationReplyTargetOutline(edgeID: edgeID, namespace: namespace)
          }
        }

      } info: {
        VaultSavedEntrySwipeInfo(
          author: author,
          createdAt: content.createdAt
        )
      } onTrigger: {
        onReply()
      }
      if depth > 0 {
        DepthIndicator(depth: depth)
          .frame(
            maxWidth: .infinity,
            alignment: .init(horizontal: .leading, vertical: .center)
          )
          .padding(.leading, 20)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 16)
  }
}

/// Author and capture time disclosed while a saved-entry Card is swiped aside.
///
/// The day header already carries the calendar day for a root placement, but a
/// reply can be authored on a later day than the tree it hangs under, so the
/// date stays beside the time instead of being inferred from the section.
private struct VaultSavedEntrySwipeInfo: View {

  @ScaledMetric(relativeTo: .caption)
  private var maximumAuthorNameWidth: CGFloat = 128

  let author: SavedListEntryAuthor
  let createdAt: Date

  var body: some View {
    VStack(alignment: .trailing, spacing: 2) {
      authorText
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .truncationMode(.tail)
        .allowsTightening(true)
        .frame(
          maxWidth: min(maximumAuthorNameWidth, 180),
          alignment: .trailing
        )
        .accessibilityLabel(
          Text(
            "Author",
            comment:
              "Accessibility label for the author revealed behind a saved entry Card."
          )
        )
        .accessibilityValue(authorText)

      Text(createdAt, format: .dateTime.hour().minute())
        .font(.system(size: 13))
        .fontWeight(.semibold)

      Text(createdAt, format: .dateTime.month(.abbreviated).day())
        .font(.system(size: 11))
    }
    .accessibilityElement(children: .combine)
    .fontDesign(.rounded)
    .monospacedDigit()
    .foregroundStyle(.secondary)
    .padding(.horizontal, 12)
  }

  private var authorText: Text {
    switch author {
    case .currentUser(let displayName):
      if let displayName {
        Text(verbatim: displayName)
      } else {
        Text(
          "You",
          comment:
            "Fallback author name for a saved entry Card created by the current user."
        )
      }

    case .contributor(let displayName):
      Text(verbatim: displayName)

    case .unknownContributor:
      Text(
        "Unknown contributor",
        comment:
          "Fallback author name when a saved entry Card creator cannot be resolved."
      )
    }
  }
}

/// Localized Home section header that emphasizes the day number and marks only
/// the current local-calendar day with the active palette tint.
struct VaultSavedDayHeader: View {

  @Environment(\.appPalette) private var palette
  @Environment(\.calendar) private var calendar
  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone

  @ScaledMetric(relativeTo: .largeTitle) private var dayFontSize: CGFloat = 48
  @ScaledMetric(relativeTo: .body) private var markerDiameter: CGFloat = 8

  let isSticked: Bool
  let day: Date

  var body: some View {
    TimelineView(.everyMinute) { timeline in
      let displayCalendar = {
        var displayCalendar = calendar
        displayCalendar.timeZone = timeZone
        return displayCalendar
      }()
      let isToday = displayCalendar.isDate(day, inSameDayAs: timeline.date)
      let dateFormatStyle = Date.FormatStyle(
        date: .omitted,
        time: .omitted,
        locale: locale,
        calendar: displayCalendar,
        timeZone: timeZone
      )
      let todayFormatStyle = Date.RelativeFormatStyle(
        allowedFields: [.day],
        presentation: .named,
        unitsStyle: .wide,
        locale: locale,
        calendar: displayCalendar
      )
      let dayNumber = displayCalendar.component(.day, from: day)
        .formatted(.number.locale(locale))
      let dateContextColor: Color = {
        switch colorSchemeContrast {
        case .standard:
          return palette.onPrimaryContainerVariant
        case .increased:
          return palette.onPrimaryContainer
        @unknown default:
          return palette.onPrimaryContainer
        }
      }()
      let headerLayout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        : AnyLayout(HStackLayout(alignment: .center, spacing: 12))

      headerLayout {
        Text(verbatim: dayNumber)
          .font(.system(size: dayFontSize, weight: .regular))
          .fontWidth(.condensed)
          .fixedSize(horizontal: false, vertical: true)
          .layoutPriority(1)
          .overlay(alignment: .topTrailing) {
            if isToday {
              // Today only; the overlay preserves the historical header layout.
              Circle()
                .fill(palette.tint)
                .frame(width: markerDiameter, height: markerDiameter)
                .offset(x: markerDiameter, y: 4)
                .accessibilityHidden(true)
            }
          }

        VStack(
          alignment: .leading,
          spacing: dynamicTypeSize.isAccessibilitySize ? 12 : 4
        ) {
          Text(day, format: dateFormatStyle.weekday(.wide))
            .font(.footnote.weight(.semibold))

          Text(day, format: dateFormatStyle.year().month(.wide))
            .font(.footnote)
            .foregroundStyle(dateContextColor)
        }
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .foregroundStyle(.appOnPrimaryContainer)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        Text(
          day,
          format: dateFormatStyle.weekday(.wide).month(.wide).day().year()
        )
      )
      .accessibilityValue(
        Text(
          verbatim: isToday ? day.formatted(todayFormatStyle) : ""
        )
      )
      .accessibilityAddTraits(.isHeader)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .animation(.smooth) {
        $0.glassEffect(isSticked ? .regular : .identity)
      }
      .padding(.horizontal, 16)
      .frame(maxWidth: .infinity, alignment: .center)
    }
  }
}

#Preview("Saved day headers") {
  PrimaryContainer(accentColor: .forest) {
    ScrollView {
      VStack(spacing: 24) {
        VaultSavedDayHeader(isSticked: false, day: .now)
        VaultSavedDayHeader(
          isSticked: false,
          day: Calendar.current.date(byAdding: .day, value: -1, to: .now)!
        )
        VaultSavedDayHeader(isSticked: true, day: .now)
      }
      .padding(.vertical)
    }
    .background(.appPrimaryContainer)
  }
}

#Preview("Saved day header - Accessibility") {
  PrimaryContainer(accentColor: .forest) {
    VaultSavedDayHeader(isSticked: false, day: .now)
      .environment(\.dynamicTypeSize, .accessibility5)
      .background(.appPrimaryContainer)
  }
}

#Preview("Saved day header - RTL") {
  PrimaryContainer(accentColor: .forest) {
    VaultSavedDayHeader(isSticked: false, day: .now)
      .background(.appPrimaryContainer)
  }
  .environment(\.locale, Locale(identifier: "ar_SA"))
  .environment(\.calendar, Calendar(identifier: .islamicUmmAlQura))
  .environment(\.layoutDirection, .rightToLeft)
  .preferredColorScheme(.dark)
}
