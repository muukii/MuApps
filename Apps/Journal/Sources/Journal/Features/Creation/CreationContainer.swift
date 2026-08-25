import SwiftUI

/// Persistence relationship represented by the currently visible composer.
///
/// Root composition creates a Home card. Reply composition appends a child to
/// an explicitly selected tree placement without depending on navigation.
enum CreationComposerPlacement {
  case root
  case reply

  /// Whether this placement represents the Home root import surface.
  var acceptsHomeDrop: Bool {
    switch self {
    case .root:
      true
    case .reply:
      false
    }
  }

  var prompt: LocalizedStringKey {
    switch self {
    case .root:
      "Write something"
    case .reply:
      "Write a reply"
    }
  }

  var postAccessibilityLabel: LocalizedStringKey {
    switch self {
    case .root:
      "Post Entry"
    case .reply:
      "Post Reply"
    }
  }
}

/// Presentation container for the Journal creation surface.
///
/// The container owns the bottom input bar and its standard SwiftUI `Menu`.
/// The caller supplies the active Creation, Reply, or Edit draft and owns every
/// mutation and persistence side effect outside this presentation boundary.
struct CreationContainer<Content: View, MenuContent: View>: View {

  private let draft: CardEditDraft
  private let isPresented: Bool
  private let purpose: EntryComposerPurpose
  private let replyTarget: SavedListReplyTarget?
  private let isReplyTargetAvailable: Bool
  private let editTargetSummary: String?
  private let isEditTargetAvailable: Bool
  private let isSubmissionAvailable: Bool
  private let focusRequestID: UUID?
  private let onConsumeFocusRequest: @MainActor @Sendable (UUID) -> Bool
  private let isProcessing: Bool
  private let onToggleTodoMode: @MainActor @Sendable () -> Void
  private let onOpenDraft: @MainActor @Sendable () -> Void
  private let onRemoveContent: @MainActor @Sendable () -> Void
  private let onSubmit: @MainActor @Sendable () -> Void
  private let onRevealReplyTarget: @MainActor @Sendable () -> Void
  private let onCancelReply: @MainActor @Sendable () -> Void
  private let onCancelEdit: @MainActor @Sendable () -> Void
  private let onDropItems: @MainActor @Sendable ([HomeDropItem]) -> Void
  private let content: Content
  private let menuContent: MenuContent

  init(
    draft: CardEditDraft,
    isPresented: Bool = true,
    purpose: EntryComposerPurpose = .post(.root),
    replyTarget: SavedListReplyTarget? = nil,
    isReplyTargetAvailable: Bool = true,
    editTargetSummary: String? = nil,
    isEditTargetAvailable: Bool = true,
    isSubmissionAvailable: Bool = true,
    focusRequestID: UUID? = nil,
    onConsumeFocusRequest: @escaping @MainActor @Sendable (UUID) -> Bool = { _ in false },
    isProcessing: Bool,
    onToggleTodoMode: @escaping @MainActor @Sendable () -> Void,
    onOpenDraft: @escaping @MainActor @Sendable () -> Void,
    onRemoveContent: @escaping @MainActor @Sendable () -> Void,
    onSubmit: @escaping @MainActor @Sendable () -> Void,
    onRevealReplyTarget: @escaping @MainActor @Sendable () -> Void = {},
    onCancelReply: @escaping @MainActor @Sendable () -> Void = {},
    onCancelEdit: @escaping @MainActor @Sendable () -> Void = {},
    onDropItems: @escaping @MainActor @Sendable ([HomeDropItem]) -> Void,
    @ViewBuilder content: () -> Content,
    @ViewBuilder menuContent: () -> MenuContent
  ) {
    self.draft = draft
    self.isPresented = isPresented
    self.purpose = purpose
    self.replyTarget = replyTarget
    self.isReplyTargetAvailable = isReplyTargetAvailable
    self.editTargetSummary = editTargetSummary
    self.isEditTargetAvailable = isEditTargetAvailable
    self.isSubmissionAvailable = isSubmissionAvailable
    self.focusRequestID = focusRequestID
    self.onConsumeFocusRequest = onConsumeFocusRequest
    self.isProcessing = isProcessing
    self.onToggleTodoMode = onToggleTodoMode
    self.onOpenDraft = onOpenDraft
    self.onRemoveContent = onRemoveContent
    self.onSubmit = onSubmit
    self.onRevealReplyTarget = onRevealReplyTarget
    self.onCancelReply = onCancelReply
    self.onCancelEdit = onCancelEdit
    self.onDropItems = onDropItems
    self.content = content()
    self.menuContent = menuContent()
  }

  @State private var composerHeight: CGFloat = 0

  var body: some View {
    content
      .environment(\.composerOverlayHeight, composerHeight)
      .safeAreaInset(edge: .bottom) {
        // The composer covers the whole navigation stack, so its height is
        // published rather than relied upon as a safe-area inset. An empty group
        // measures as zero, which clears the reservation with the composer.
        Group {
          if isPresented {
            VStack(spacing: 8) {
              if let editTargetSummary {
                CreationEditTargetStrip(
                  summary: editTargetSummary,
                  isAvailable: isEditTargetAvailable,
                  isProcessing: isProcessing,
                  onCancelEdit: onCancelEdit
                )
              } else if let replyTarget, isReplyTargetAvailable == false {
                CreationReplyTargetStrip(
                  summary: replyTarget.displaySummary,
                  isAvailable: isReplyTargetAvailable,
                  onCancelReply: onCancelReply
                )
              }

              if replyTarget != nil, isReplyTargetAvailable {
                CreationReplyingIndicator(
                  onRevealReplyTarget: onRevealReplyTarget,
                  onCancelReply: onCancelReply
                )
                .anchorPreference(
                  key: CreationReplyConnectorAnchorPreferenceKey.self,
                  value: .bounds
                ) { anchor in
                  [.indicator: anchor]
                }
                .frame(maxWidth: .infinity, alignment: .leading)
              }

              EntryComposerInputBar(
                draft: draft,
                purpose: purpose,
                isSubmissionAvailable: isSubmissionAvailable,
                focusRequestID: focusRequestID,
                onConsumeFocusRequest: onConsumeFocusRequest,
                isProcessing: isProcessing,
                onToggleTodoMode: onToggleTodoMode,
                onOpenDraft: onOpenDraft,
                onRemoveContent: onRemoveContent,
                onSubmit: onSubmit
              ) {
                menuContent
              }
              .dropDestination(
                for: HomeDropItem.self,
                isEnabled: purpose.acceptsHomeDrop && isProcessing == false
              ) { items, _ in
                onDropItems(items)
              }
            }
            .frame(maxWidth: CreationContainerMetrics.maximumComposerWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, CreationContainerMetrics.horizontalPadding)
            .padding(.bottom, 8)
          }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
          proxy.size.height
        } action: { height in
          composerHeight = height
        }
      }
      .coordinateSpace(name: CreationReplyConnectorCoordinateSpace.name)
      .overlayPreferenceValue(CreationReplyConnectorAnchorPreferenceKey.self) { anchors in
        GeometryReader { proxy in
          if let replyTarget,
            isReplyTargetAvailable,
            let targetAnchor = anchors[.target],
            let indicatorAnchor = anchors[.indicator]
          {
            CreationReplyThread(
              targetFrame: proxy[targetAnchor],
              indicatorFrame: proxy[indicatorAnchor]
            )
            .id(replyTarget.cardID)
          }
        }
        .allowsHitTesting(false)
      }
  }
}

/// Detached Reply context displayed independently above the input bar.
///
/// The target summary is a value captured when Reply was selected. An
/// unavailable target remains visible so authored input never silently changes
/// from a child Reply into a new Home root. Available Reply state is instead
/// conveyed by the Replying indicator, thread, and matched target outline.
struct CreationReplyTargetStrip: View {

  let summary: String
  let isAvailable: Bool
  let onCancelReply: @MainActor @Sendable () -> Void

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: isAvailable ? "arrowshape.turn.up.left" : "exclamationmark.triangle")
        .foregroundStyle(isAvailable ? Color.secondary : Color.orange)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        Text("Replying to", comment: "Label above the composer for the selected Reply target.")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)

        Text(summary)
          .font(.subheadline)
          .lineLimit(1)

        if isAvailable == false {
          Text(
            "Reply target is no longer available",
            comment: "Error shown when the selected parent card was deleted or became unavailable."
          )
          .font(.caption)
          .foregroundStyle(.orange)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      Button(action: onCancelReply) {
        Image(systemName: "xmark")
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(width: 14, height: 14)
          .frame(width: 36, height: 36)
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(.regularMaterial, in: .rect(cornerRadius: 18, style: .continuous))
  }
}

/// Visible knot for an available Reply, placed directly above the input bar.
///
/// The companion thread starts at this indicator's trailing edge. Its Replying
/// label reveals the selected Card, while the separate cancel control leaves
/// the active Reply without restoring the former full-width target strip.
private struct CreationReplyingIndicator: View {

  let onRevealReplyTarget: @MainActor @Sendable () -> Void
  let onCancelReply: @MainActor @Sendable () -> Void

  var body: some View {
    HStack(spacing: 6) {
      Button(action: onRevealReplyTarget) {
        HStack(spacing: 6) {
          Image(systemName: "arrowshape.turn.up.left.fill")
            .font(.caption.weight(.semibold))
            .accessibilityHidden(true)

          Text("Replying", comment: "Compact indicator above the input for an active Reply.")
            .font(.caption.weight(.semibold))
        }
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Show Reply Target")
      .accessibilityHint("Scrolls to the selected Reply target.")
      .accessibilityIdentifier("replying-indicator")

      Button(action: onCancelReply) {
        Image(systemName: "xmark")
          .font(.caption2.weight(.bold))
          .frame(width: 24, height: 24)
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Cancel Reply")
    }
    .foregroundStyle(.secondary)
    .padding(.leading, 10)
    .padding(.trailing, 4)
    .frame(minHeight: 32)
    .background(.regularMaterial, in: Capsule())
    .overlay {
      Capsule()
        .stroke(.tint.opacity(0.35), lineWidth: 1)
    }
  }
}

/// Detached saved-entry context displayed above the shared input bar.
///
/// The summary and availability are values supplied by Home. Cancelling drops
/// only the detached edit session, revealing the untouched Root or Reply draft
/// that was visible before Edit began.
struct CreationEditTargetStrip: View {

  let summary: String
  let isAvailable: Bool
  let isProcessing: Bool
  let onCancelEdit: @MainActor @Sendable () -> Void

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: isAvailable ? "pencil" : "exclamationmark.triangle")
        .foregroundStyle(isAvailable ? Color.secondary : Color.orange)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 2) {
        Text("Editing", comment: "Label above the composer while editing a saved entry.")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)

        Text(summary)
          .font(.subheadline)
          .lineLimit(1)

        if isAvailable == false {
          Text(
            "Entry is no longer available",
            comment:
              "Error shown when the saved entry being edited was deleted or became unavailable."
          )
          .font(.caption)
          .foregroundStyle(.orange)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      Button(action: onCancelEdit) {
        Image(systemName: "xmark")
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(width: 14, height: 14)
          .frame(width: 36, height: 36)
      }
      .buttonStyle(.plain)
      .disabled(isProcessing)
      .accessibilityLabel("Cancel Editing")
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(.regularMaterial, in: .rect(cornerRadius: 18, style: .continuous))
  }
}

extension EnvironmentValues {

  /// Height the floating composer covers at the bottom of every screen below it.
  ///
  /// The composer is installed outside the navigation stack so a single bar can
  /// follow every pushed screen. A `safeAreaInset` does not cross that boundary,
  /// so scrolling screens read this value and inset their own scroll content
  /// instead. Without it a list's last row can never be scrolled clear of the bar.
  @Entry var composerOverlayHeight: CGFloat = 0
}
