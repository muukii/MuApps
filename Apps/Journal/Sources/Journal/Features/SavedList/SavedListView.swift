import AppUIComponents
import CloudKit
import JournalVault
import MuColor
import SwiftData
import SwiftUI
import TypedIdentifier
import WidgetKit

/// Value-based destinations retained outside Home's tree interaction.
enum SavedListNavigationRoute: Hashable {
  case locations
}

/// Stable identifiers retained while the destructive confirmation is visible.
///
/// The dialog deliberately does not keep SwiftData models alive after the row's
/// context menu closes. The selected vault resolves the mutation from these IDs.
private struct VaultSavedEntryDeleteCandidate {
  let edgeID: JournalVault.CardEdge.TypedID
  let cardID: JournalVault.Card.TypedID
}

/// Vault-backed entries list.
///
/// This screen intentionally reads only the selected `VaultInstance`. It does
/// not receive any legacy persistence container; legacy data enters the current
/// UI only after the sync layer has imported it into a vault store.
struct SavedListView: View {

  @Environment(JournalVaultRuntime.self) private var vaultRuntime

  @Binding private var selectedContentKind: JournalVault.Card.Kind?
  private let replyTarget: SavedListReplyTarget?
  private let editTargetCardID: JournalVault.Card.TypedID?
  private let isExternalMutationDisabled: Bool
  private let onStartEntry: (@MainActor @Sendable (EmptyVaultEntryStart) -> Void)?
  @Binding private var scrollRequest: SavedListScrollRequest?
  @Binding private var replyTargetRevealRequest: SavedListReplyTargetRevealRequest?
  private let onSelectReplyTarget: @MainActor (SavedListReplyTarget) -> Void
  private let onReplyTargetAvailabilityChange: @MainActor (Bool) -> Void
  private let onBeginEditing: @MainActor (SavedEntryEditTarget) -> Void
  private let onEditTargetAvailabilityChange: @MainActor (Bool) -> Void

  init(
    selectedContentKind: Binding<JournalVault.Card.Kind?> = .constant(nil),
    replyTarget: SavedListReplyTarget? = nil,
    editTargetCardID: JournalVault.Card.TypedID? = nil,
    isExternalMutationDisabled: Bool = false,
    onStartEntry: (@MainActor @Sendable (EmptyVaultEntryStart) -> Void)? = nil,
    scrollRequest: Binding<SavedListScrollRequest?> = .constant(nil),
    replyTargetRevealRequest: Binding<SavedListReplyTargetRevealRequest?> = .constant(nil),
    onSelectReplyTarget: @escaping @MainActor (SavedListReplyTarget) -> Void = {
      _ in
    },
    onReplyTargetAvailabilityChange: @escaping @MainActor (Bool) -> Void = {
      _ in
    },
    onBeginEditing: @escaping @MainActor (SavedEntryEditTarget) -> Void = {
      _ in
    },
    onEditTargetAvailabilityChange: @escaping @MainActor (Bool) -> Void = {
      _ in
    }
  ) {
    _selectedContentKind = selectedContentKind
    self.replyTarget = replyTarget
    self.editTargetCardID = editTargetCardID
    self.isExternalMutationDisabled = isExternalMutationDisabled
    self.onStartEntry = onStartEntry
    _scrollRequest = scrollRequest
    _replyTargetRevealRequest = replyTargetRevealRequest
    self.onSelectReplyTarget = onSelectReplyTarget
    self.onReplyTargetAvailabilityChange = onReplyTargetAvailabilityChange
    self.onBeginEditing = onBeginEditing
    self.onEditTargetAvailabilityChange = onEditTargetAvailabilityChange
  }

  var body: some View {
    Group {
      if let vault = vaultRuntime.selectedVault,
        vaultRuntime.selectedVaultState == .active
      {
        VaultSavedListContentView(
          vault: vault,
          selectedContentKind: $selectedContentKind,
          replyTarget: replyTarget,
          editTargetCardID: editTargetCardID,
          isExternalMutationDisabled: isExternalMutationDisabled,
          onStartEntry: onStartEntry,
          scrollRequest: $scrollRequest,
          replyTargetRevealRequest: $replyTargetRevealRequest,
          onSelectReplyTarget: onSelectReplyTarget,
          onReplyTargetAvailabilityChange: onReplyTargetAvailabilityChange,
          onBeginEditing: onBeginEditing,
          onEditTargetAvailabilityChange: onEditTargetAvailabilityChange
        )
        .modelContainer(vault.contentStore.container)
      } else {
        ContentUnavailableView("Vault Not Ready", systemImage: "externaldrive")
          .onChange(of: replyTarget, initial: true) { _, replyTarget in
            // Removing the live query surface must invalidate a retained Reply
            // immediately. The target stays visible, but cannot post until an
            // active query validates the placement again.
            onReplyTargetAvailabilityChange(replyTarget == nil)
          }
          .onChange(of: editTargetCardID, initial: true) { _, editTargetCardID in
            onEditTargetAvailabilityChange(editTargetCardID == nil)
          }
      }
    }
  }
}

/// Live SwiftData-backed content for the selected vault.
///
/// `SavedListView` installs the selected vault's `ModelContainer`; this view
/// observes `CardEdge` rows and traverses relationships to cards, attachments,
/// and resources. CloudKit imports update SwiftData models, and this view
/// responds through normal SwiftData observation rather than a manual reload.
private struct VaultSavedListContentView: View {

  let vault: VaultInstance

  @Binding var selectedContentKind: JournalVault.Card.Kind?
  let replyTarget: SavedListReplyTarget?
  let editTargetCardID: JournalVault.Card.TypedID?
  let isExternalMutationDisabled: Bool
  let onStartEntry: (@MainActor @Sendable (EmptyVaultEntryStart) -> Void)?
  @Binding var scrollRequest: SavedListScrollRequest?
  @Binding var replyTargetRevealRequest: SavedListReplyTargetRevealRequest?
  let onSelectReplyTarget: @MainActor (SavedListReplyTarget) -> Void
  let onReplyTargetAvailabilityChange: @MainActor (Bool) -> Void
  let onBeginEditing: @MainActor (SavedEntryEditTarget) -> Void
  let onEditTargetAvailabilityChange: @MainActor (Bool) -> Void

  @Environment(\.appPalette) private var palette
  @Environment(JournalVaultRuntime.self) private var vaultRuntime
  @Environment(\.scenePhase) private var scenePhase

  @Query
  private var edges: [JournalVault.CardEdge]

  @Query
  private var cardAuthors: [JournalVault.VaultRecordAuthor]

  @Namespace private var namespace
  @State private var sharePreviewPresentation: EntrySharePreviewPresentation?
  @State private var isEditDraftLoading = false
  @State private var isDeletingEntry = false
  @State private var todoCompletionMutationCardIDs: Set<JournalVault.Card.TypedID> = []
  @State private var editErrorMessage: String?
  @State private var deleteErrorMessage: String?
  @State private var todoCompletionErrorMessage: String?
  @State private var deleteCandidate: VaultSavedEntryDeleteCandidate?

  init(
    vault: VaultInstance,
    selectedContentKind: Binding<JournalVault.Card.Kind?>,
    replyTarget: SavedListReplyTarget?,
    editTargetCardID: JournalVault.Card.TypedID?,
    isExternalMutationDisabled: Bool,
    onStartEntry: (@MainActor @Sendable (EmptyVaultEntryStart) -> Void)?,
    scrollRequest: Binding<SavedListScrollRequest?>,
    replyTargetRevealRequest: Binding<SavedListReplyTargetRevealRequest?>,
    onSelectReplyTarget: @escaping @MainActor (SavedListReplyTarget) -> Void,
    onReplyTargetAvailabilityChange: @escaping @MainActor (Bool) -> Void,
    onBeginEditing: @escaping @MainActor (SavedEntryEditTarget) -> Void,
    onEditTargetAvailabilityChange: @escaping @MainActor (Bool) -> Void
  ) {
    self.vault = vault
    _selectedContentKind = selectedContentKind
    self.replyTarget = replyTarget
    self.editTargetCardID = editTargetCardID
    self.isExternalMutationDisabled = isExternalMutationDisabled
    self.onStartEntry = onStartEntry
    _scrollRequest = scrollRequest
    _replyTargetRevealRequest = replyTargetRevealRequest
    self.onSelectReplyTarget = onSelectReplyTarget
    self.onReplyTargetAvailabilityChange = onReplyTargetAvailabilityChange
    self.onBeginEditing = onBeginEditing
    self.onEditTargetAvailabilityChange = onEditTargetAvailabilityChange
    _edges = Query(
      filter: #Predicate<JournalVault.CardEdge> { edge in
        edge.deletedAt == nil
      },
      sort: [
        SortDescriptor(\JournalVault.CardEdge.createdAt, order: .reverse),
        SortDescriptor(\JournalVault.CardEdge.sortIndex),
      ],
      animation: .smooth
    )
    let cardRecordType = JournalVault.VaultRecordType.card.rawValue
    _cardAuthors = Query(
      filter: #Predicate<JournalVault.VaultRecordAuthor> { author in
        author.recordType == cardRecordType
      }
    )
  }

  var body: some View {
    let authorDirectory = SavedListEntryAuthorDirectory(
      currentUserLookup: vault.currentUserActorIDLookup,
      cachedCurrentUserID: vault.currentUserActorID,
      share: vaultRuntime.collaborationShares[vault.vaultID]
    )

    VaultSavedListTreeSurface(
      namespace: namespace,
      vault: vault,
      edges: edges,
      cardCreatorIdentities: cardCreatorIdentities,
      authorDirectory: authorDirectory,
      selectedContentKind: $selectedContentKind,
      replyTarget: replyTarget,
      scrollRequest: $scrollRequest,
      replyTargetRevealRequest: $replyTargetRevealRequest,
      onSelectReplyTarget: selectReplyTarget,
      onShare: presentSharePreview,
      onEdit: presentEditDraft,
      onRequestDelete: { edge, card in
        deleteCandidate = VaultSavedEntryDeleteCandidate(
          edgeID: edge.typedID,
          cardID: card.typedID
        )
      },
      onToggleTodoCompletion: toggleTodoCompletion,
      onReplyTargetAvailabilityChange: onReplyTargetAvailabilityChange,
      editTargetCardID: editTargetCardID,
      onEditTargetAvailabilityChange: onEditTargetAvailabilityChange,
      onStartEntry: onStartEntry,
      onRefresh: {
        await vaultRuntime.refresh()
        await refreshAuthorContext()
      }
    )
    .environment(
      \.savedListMutationDisabled,
      isExternalMutationDisabled || isEditDraftLoading || isDeletingEntry
        || todoCompletionMutationCardIDs.isEmpty == false
    )
    .frameAdaptive()
    .scrollContentBackground(.hidden)
    .background(.background)
    .task(id: vault.vaultID) {
      await refreshAuthorContext()

      #if os(iOS)
        for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged) {
          guard Task.isCancelled == false else { return }
          vaultRuntime.invalidateCloudKitAccountPresentationState()
          await refreshAuthorContext()
        }
      #endif
    }
    .onChange(of: scenePhase) { _, phase in
      guard phase == .active else { return }
      Task { @MainActor in
        await refreshAuthorContext()
      }
    }
    .toolbar {
      ToolbarItem(placement: .appTrailingAction) {
        VaultSavedListContentFilterMenu(selection: $selectedContentKind)
      }
    }
    .sheet(item: $sharePreviewPresentation) { presentation in
      EntrySharePreviewScreen(
        snapshot: presentation.snapshot,
        palette: presentation.palette
      )
    }
    .alert("Could Not Edit Entry", isPresented: editErrorPresentation) {
      Button("OK", role: .cancel) {}
    } message: {
      if let editErrorMessage {
        Text(editErrorMessage)
      }
    }
    .alert("Could Not Delete Entry", isPresented: deleteErrorPresentation) {
      Button("OK", role: .cancel) {}
    } message: {
      if let deleteErrorMessage {
        Text(deleteErrorMessage)
      }
    }
    .alert(
      "Could Not Update Todo",
      isPresented: todoCompletionErrorPresentation
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      if let todoCompletionErrorMessage {
        Text(todoCompletionErrorMessage)
      }
    }
    .confirmationDialog(
      "Delete Entry",
      isPresented: deleteConfirmationPresentation,
      titleVisibility: .visible,
      presenting: deleteCandidate
    ) { entry in
      Button("Delete Entry", role: .destructive) {
        deleteCandidate = nil
        Task { @MainActor in
          await deleteEntry(entry)
        }
      }
      Button("Cancel", role: .cancel) {
        deleteCandidate = nil
      }
    } message: { _ in
      Text(
        "This entry and its connected entries will be removed from this vault. Synced copies are deleted through iCloud."
      )
    }
  }

  /// Server-confirmed creator state keyed by the Card UUID carried in each
  /// Card record's stable CloudKit record name.
  private var cardCreatorIdentities: [JournalVault.Card.TypedID: SavedListCardCreatorIdentity] {
    var result: [JournalVault.Card.TypedID: SavedListCardCreatorIdentity] = [:]
    for author in cardAuthors {
      guard let cardID = UUID(uuidString: author.recordName) else {
        continue
      }
      result[.init(cardID)] = .synced(author.actorID)
    }
    return result
  }

  /// Refreshes only the identity sources needed by the iOS swipe disclosure.
  /// Native macOS has no swipe-info surface and therefore starts no lookup.
  private func refreshAuthorContext() async {
    #if os(iOS)
      await vault.refreshCurrentUserActorID()

      guard vault.descriptor.isShared else { return }
      await vaultRuntime.refreshCollaborationShares()
    #endif
  }

  private var deleteConfirmationPresentation: Binding<Bool> {
    Binding {
      deleteCandidate != nil
    } set: { isPresented in
      if isPresented == false {
        deleteCandidate = nil
      }
    }
  }

  /// Detaches the Card selected by a context-menu Reply action from the live
  /// SwiftData model before lifting it to composer state.
  private func selectReplyTarget(
    card: JournalVault.Card
  ) {
    onSelectReplyTarget(
      SavedListReplyTarget(
        vaultID: vault.vaultID,
        cardID: card.typedID,
        displaySummary: card.replyDisplaySummary
      )
    )
  }

  private var editErrorPresentation: Binding<Bool> {
    Binding {
      editErrorMessage != nil
    } set: { isPresented in
      if isPresented == false {
        editErrorMessage = nil
      }
    }
  }

  private var deleteErrorPresentation: Binding<Bool> {
    Binding {
      deleteErrorMessage != nil
    } set: { isPresented in
      if isPresented == false {
        deleteErrorMessage = nil
      }
    }
  }

  private var todoCompletionErrorPresentation: Binding<Bool> {
    Binding {
      todoCompletionErrorMessage != nil
    } set: { isPresented in
      if isPresented == false {
        todoCompletionErrorMessage = nil
      }
    }
  }

  private func presentEditDraft(for card: JournalVault.Card) {
    guard isExternalMutationDisabled == false, isEditDraftLoading == false,
      isDeletingEntry == false
    else {
      return
    }

    isEditDraftLoading = true
    let cardID = card.typedID
    let displaySummary = card.replyDisplaySummary
    let contentStore = vault.contentStore

    Task { @MainActor in
      defer { isEditDraftLoading = false }

      do {
        onBeginEditing(
          SavedEntryEditTarget(
            vaultID: vault.vaultID,
            cardID: cardID,
            displaySummary: displaySummary,
            draft: try await card.editDraft(store: contentStore)
          )
        )
      } catch {
        editErrorMessage = error.localizedDescription
      }
    }
  }

  private func presentSharePreview(
    edge: JournalVault.CardEdge,
    card: JournalVault.Card
  ) {
    sharePreviewPresentation = EntrySharePreviewPresentation(
      snapshot: EntryShareSnapshot(
        source: card.shareSource(
          edgeID: edge.typedID,
          store: vault.contentStore
        )
      ),
      palette: palette
    )
  }

  /// Completes or reopens a Todo through the selected vault's transactional
  /// mutation boundary. SwiftData drives the visible row update; the explicit
  /// widget reload keeps the read-only latest-entry projection aligned.
  private func toggleTodoCompletion(_ card: JournalVault.Card) {
    let cardID = card.typedID
    guard card.kind == .todo,
      todoCompletionMutationCardIDs.contains(cardID) == false
    else {
      return
    }

    let shouldComplete = card.isCompleted == false
    todoCompletionMutationCardIDs.insert(cardID)

    Task { @MainActor in
      defer { todoCompletionMutationCardIDs.remove(cardID) }

      do {
        guard let vault = vaultRuntime.selectedVault else {
          throw VaultSavedEntryEditDraftError.vaultUnavailable
        }

        let didChange = try vault.contentStore.setTodoCompletion(
          cardID: cardID,
          isCompleted: shouldComplete
        )
        guard didChange else { return }

        await vaultRuntime.refresh()
        WidgetCenter.shared.reloadTimelines(
          ofKind: JournalWidgetKind.latestNote
        )
      } catch {
        todoCompletionErrorMessage = error.localizedDescription
      }
    }
  }

  @MainActor
  private func deleteEntry(_ candidate: VaultSavedEntryDeleteCandidate) async {
    guard isExternalMutationDisabled == false, isDeletingEntry == false,
      isEditDraftLoading == false
    else {
      return
    }

    isDeletingEntry = true
    defer { isDeletingEntry = false }

    do {
      guard let vault = vaultRuntime.selectedVault else {
        throw VaultSavedEntryEditDraftError.vaultUnavailable
      }

      // Live tree rows observe `deletedAt` directly, so they can disappear
      // before `@Query` publishes its animated result change. Animate the
      // synchronous main-context mutation itself as well.
      try withAnimation(.smooth) {
        try vault.contentStore.deleteCardEdge(edgeID: candidate.edgeID)
      }
      await vaultRuntime.refresh()
      WidgetCenter.shared.reloadTimelines(ofKind: JournalWidgetKind.latestNote)
    } catch {
      deleteErrorMessage = error.localizedDescription
    }
  }
}

/// Owns Home's live tree traversal boundary.
///
/// The parent screen owns presentations and mutations. This surface owns only
/// the query-backed list structure, so changing an edit or delete presentation
/// does not require the parent `body` to rebuild a detached content tree.
private struct VaultSavedListTreeSurface: View {

  let namespace: Namespace.ID
  let vault: VaultInstance
  let edges: [JournalVault.CardEdge]
  let cardCreatorIdentities: [JournalVault.Card.TypedID: SavedListCardCreatorIdentity]
  let authorDirectory: SavedListEntryAuthorDirectory
  @Binding var selectedContentKind: JournalVault.Card.Kind?
  let replyTarget: SavedListReplyTarget?
  @Binding var scrollRequest: SavedListScrollRequest?
  @Binding var replyTargetRevealRequest: SavedListReplyTargetRevealRequest?
  let onSelectReplyTarget: @MainActor (JournalVault.Card) -> Void
  let onShare: @MainActor (JournalVault.CardEdge, JournalVault.Card) -> Void
  let onEdit: @MainActor (JournalVault.Card) -> Void
  let onRequestDelete: @MainActor (JournalVault.CardEdge, JournalVault.Card) -> Void
  let onToggleTodoCompletion: @MainActor (JournalVault.Card) -> Void
  let onReplyTargetAvailabilityChange: @MainActor (Bool) -> Void
  let editTargetCardID: JournalVault.Card.TypedID?
  let onEditTargetAvailabilityChange: @MainActor (Bool) -> Void
  let onStartEntry: (@MainActor @Sendable (EmptyVaultEntryStart) -> Void)?
  let onRefresh: @MainActor @Sendable () async -> Void

  @Environment(\.calendar) private var calendar
  @Environment(\.composerOverlayHeight) private var composerOverlayHeight
  @Namespace private var navigationTransitionNamespace

  var body: some View {
    let rootEdges = VaultSavedListTreeTraversal.activeResolvedRoots(from: edges)
    let visibleRootEdges = VaultSavedListTreeTraversal.visibleRoots(
      from: rootEdges,
      selectedContentKind: selectedContentKind
    )
    let visibleSections = VaultSavedDaySection.sections(
      for: visibleRootEdges,
      calendar: calendar
    )
    let allEdgeIDs = VaultSavedListTreeTraversal.activeResolvedEdgeIDs(
      from: edges
    )
    let allCardIDs = Set(
      edges.compactMap { edge in
        edge.deletedAt == nil ? edge.card?.typedID : nil
      })
    let visibleRootEdgeIDs = Set(visibleRootEdges.map(\.typedID))
    let replyTargetResolution = SavedListReplyTargetResolution(
      replyTarget: replyTarget,
      currentVaultID: vault.vaultID,
      edges: edges
    )
    let replyTargetRevealResolution = SavedListReplyTargetResolution(
      replyTarget: replyTargetRevealRequest?.target,
      currentVaultID: vault.vaultID,
      edges: edges
    )
    let replyTargetRevealOwnerRootEdgeID = replyTargetRevealResolution.ownerRootEdgeID(
      in: rootEdges
    )
    let locationPins = Self.savedLocationPins(
      for: VaultSavedListTreeTraversal.visiblePlacements(
        in: visibleRootEdges,
        selectedContentKind: selectedContentKind
      )
    )

    ScrollViewReader { proxy in
      ScrollView {
        VStack(spacing: 0) {
          SavedListSyncPullControl(vault: vault, onRefresh: onRefresh)
          if visibleSections.isEmpty {
            // Keep the empty/filter message inside the scroll surface so a
            // pull over its content also reveals sync status.
            VaultSavedListEmptyState(
              hasAnyRootEntries: rootEdges.isEmpty == false,
              selectedContentKind: selectedContentKind,
              onStartEntry: onStartEntry,
              onShowAllEntries: { selectedContentKind = nil }
            )
          } else {
            savedListContent(
              sections: visibleSections,
              locationPins: locationPins,
              replyTargetEdgeID: replyTargetResolution.edgeID
            )
          }
        }
      }
      .contentMargins(
        .bottom,
        composerOverlayHeight,
        for: .scrollContent
      )
      .scrollEdgeEffectStyle(.soft, for: .vertical)
      .scrollDismissesKeyboard(.interactively)
      .scrollBounceBehavior(.always, axes: .vertical)
      .overlayPreferenceValue(SavedListRenderedEdgeIDsPreferenceKey.self) {
        renderedEdgeIDs in
        SavedListScrollCoordinator(
          request: $scrollRequest,
          allEdgeIDs: allEdgeIDs,
          rootEdges: rootEdges,
          visibleRootEdgeIDs: visibleRootEdgeIDs,
          selectedContentKind: selectedContentKind,
          renderedEdgeIDs: renderedEdgeIDs,
          proxy: proxy
        )
      }
    }
    .background {
      SavedListReplyTargetRevealCoordinator(
        request: $replyTargetRevealRequest,
        currentVaultID: vault.vaultID,
        targetEdgeID: replyTargetRevealResolution.edgeID,
        ownerRootEdgeID: replyTargetRevealOwnerRootEdgeID,
        onIssueScrollRequest: { scrollRequest = $0 }
      )
      SavedListReplyTargetAvailabilityReporter(
        resolution: replyTargetResolution,
        onAvailabilityChange: onReplyTargetAvailabilityChange
      )
      SavedListEditTargetAvailabilityReporter(
        editTargetCardID: editTargetCardID,
        allCardIDs: allCardIDs,
        onAvailabilityChange: onEditTargetAvailabilityChange
      )
    }
    .navigationDestination(for: SavedListNavigationRoute.self) { route in
      switch route {
      case .locations:
        VaultSavedLocationsMapView(pins: locationPins)
          .appZoomNavigationTransition(
            sourceID: VaultSavedLocationsMapTransition.id,
            in: navigationTransitionNamespace
          )
      }
    }
  }

  /// Builds the map header and one lazy stack whose direct children are the
  /// live recursive row views. A root adapter keeps its stable id even when the
  /// root card is filtered out so the two-stage Reply reveal can materialize its
  /// descendants first.
  private func savedListContent(
    sections: [VaultSavedDaySection],
    locationPins: [VaultSavedLocationPin],
    replyTargetEdgeID: JournalVault.CardEdge.TypedID?
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      if locationPins.isEmpty == false {
        VaultSavedLocationsMapNavigationHeader(
          pins: locationPins,
          transitionNamespace: navigationTransitionNamespace
        )
        .padding(.horizontal, savedListPadding)
      }

      LazyVStack(
        alignment: .leading,
        spacing: VaultSavedEntryTreeMetrics.nodeSpacing,
        pinnedViews: .sectionHeaders
      ) {
        ForEach(sections) { section in
          Section {
            ForEach(section.roots, id: \.typedID) { root in
              VaultSavedEntryTreeRows(
                namespace: namespace,
                edge: root,
                store: vault.contentStore,
                cardCreatorIdentities: cardCreatorIdentities,
                authorDirectory: authorDirectory,
                depth: 0,
                selectedContentKind: selectedContentKind,
                ancestorEdgeIDs: [],
                replyTargetEdgeID: replyTargetEdgeID,
                onReply: onSelectReplyTarget,
                onShare: onShare,
                onEdit: onEdit,
                onRequestDelete: onRequestDelete,
                onToggleTodoCompletion: onToggleTodoCompletion
              )
              .id(root.typedID)
            }
          } header: {
            StickyContainer { isSticked in
              VaultSavedDayHeader(
                isSticked: isSticked,
                day: section.day
              )
              .padding(.vertical, daySectionTopSpacing)
            }
          }
        }
      }
    }
  }

  /// Location annotations for matching placements in visible rooted trees.
  ///
  /// Locations belong to authored cards, so duplicate placements collapse by
  /// card id just as they did in the previous Home implementation.
  private static func savedLocationPins(
    for edges: [JournalVault.CardEdge]
  ) -> [VaultSavedLocationPin] {
    var pinsByCardID: [JournalVault.Card.TypedID: VaultSavedLocationPin] = [:]

    for edge in edges {
      guard let card = edge.card, let coordinate = card.location else {
        continue
      }
      pinsByCardID[card.typedID] = VaultSavedLocationPin(
        id: card.typedID,
        coordinate: coordinate,
        createdAt: card.createdAt
      )
    }

    return pinsByCardID.values.sorted { lhs, rhs in
      if lhs.createdAt != rhs.createdAt {
        return lhs.createdAt > rhs.createdAt
      }
      return lhs.id.raw.uuidString > rhs.id.raw.uuidString
    }
  }
}

/// Collects the active Home rows currently materialized by the lazy stack.
struct SavedListRenderedEdgeIDsPreferenceKey: PreferenceKey {
  static var defaultValue: Set<JournalVault.CardEdge.TypedID> { [] }

  static func reduce(
    value: inout Set<JournalVault.CardEdge.TypedID>,
    nextValue: () -> Set<JournalVault.CardEdge.TypedID>
  ) {
    value.formUnion(nextValue())
  }
}

private struct StickyContainer<Content: View>: View {

  let content: (Bool) -> Content
  @State private var isSticked: Bool = false

  init(@ViewBuilder content: @escaping (Bool) -> Content) {
    self.content = content
  }

  var body: some View {
    content(isSticked)
      .onGeometryChange(for: Bool.self) {
        // 20pt is just approximate value
        return $0.frame(in: .scrollView).minY <= 20
      } action: { newValue in
        isSticked = newValue
      }
  }
}

/// Resolves one post-success reveal against Home's query, live tree, and lazy
/// layout state.
private struct SavedListScrollCoordinator: View {

  @Binding var request: SavedListScrollRequest?
  let allEdgeIDs: Set<JournalVault.CardEdge.TypedID>
  let rootEdges: [JournalVault.CardEdge]
  let visibleRootEdgeIDs: Set<JournalVault.CardEdge.TypedID>
  let selectedContentKind: JournalVault.Card.Kind?
  let renderedEdgeIDs: Set<JournalVault.CardEdge.TypedID>
  let proxy: ScrollViewProxy

  var body: some View {
    let resolution = resolution

    Color.clear
      .frame(width: 0, height: 0)
      .task(id: resolution) {
        await apply(resolution)
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }

  /// Coalesces volatile query and lazy-layout inputs into the next semantic
  /// action. Intermediate rendered-id sets that resolve identically therefore
  /// do not restart the task within one layout frame.
  private var resolution: SavedListScrollResolution? {
    guard let request else { return nil }
    let targetIsVisibleInOwnerRoot =
      rootEdges.first {
        $0.typedID == request.ownerRootEdgeID
      }.map { root in
        VaultSavedListTreeTraversal.containsVisiblePlacement(
          edgeID: request.targetEdgeID,
          in: root,
          selectedContentKind: selectedContentKind
        )
      } ?? false

    return request.resolution(
      allEdgeIDs: allEdgeIDs,
      visibleRootEdgeIDs: visibleRootEdgeIDs,
      targetIsVisibleInOwnerRoot: targetIsVisibleInOwnerRoot,
      renderedEdgeIDs: renderedEdgeIDs
    )
  }

  /// Crosses the current layout update boundary before applying the latest
  /// resolution. A changed resolution cancels this task before it can act on
  /// stale query or materialization state.
  private func apply(_ resolution: SavedListScrollResolution?) async {
    guard let resolution else { return }

    await Task.yield()
    guard Task.isCancelled == false else { return }

    switch resolution {
    case .waitForQuery:
      return
    case .materializeOwnerRoot(let ownerRootEdgeID):
      withAnimation(.smooth) {
        proxy.scrollTo(ownerRootEdgeID, anchor: .top)
      }
    case .revealRoot(let targetEdgeID):
      withAnimation(.smooth) {
        proxy.scrollTo(targetEdgeID, anchor: .top)
      }
      consumeRequest()
    case .revealReply(let targetEdgeID):
      withAnimation(.smooth) {
        proxy.scrollTo(targetEdgeID, anchor: .center)
      }
      consumeRequest()
    case .consumeWithoutScrolling:
      consumeRequest()
    }
  }

  private func consumeRequest() {
    request = nil
  }
}

/// Turns a Replying-indicator tap into Home's existing two-stage scroll flow.
///
/// This coordinator resolves the Card's current edge only from the live query.
/// It deliberately does not reuse a rendered frame or retained topology, so a
/// scroll gesture cannot make the Reply thread point at a viewport substitute.
private struct SavedListReplyTargetRevealCoordinator: View {

  @Binding var request: SavedListReplyTargetRevealRequest?
  let currentVaultID: VaultID
  let targetEdgeID: JournalVault.CardEdge.TypedID?
  let ownerRootEdgeID: JournalVault.CardEdge.TypedID?
  let onIssueScrollRequest: @MainActor (SavedListScrollRequest) -> Void

  var body: some View {
    let resolution = resolution

    Color.clear
      .frame(width: 0, height: 0)
      .task(id: resolution) {
        await apply(resolution)
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }

  private var resolution: SavedListReplyTargetRevealResolution? {
    guard let request else { return nil }
    return request.resolution(
      currentVaultID: currentVaultID,
      targetEdgeID: targetEdgeID,
      ownerRootEdgeID: ownerRootEdgeID
    )
  }

  /// Waits one layout turn so a request arriving with a query update cannot
  /// issue a scroll for a stale target/owner pair.
  private func apply(_ resolution: SavedListReplyTargetRevealResolution?) async {
    guard let resolution else { return }

    await Task.yield()
    guard Task.isCancelled == false else { return }

    switch resolution {
    case .waitForTarget(_):
      return
    case .issue(_, let scrollRequest):
      onIssueScrollRequest(scrollRequest)
      request = nil
    case .consume(_):
      request = nil
    }
  }
}

/// Resolves the selected Card's current presentation edge from the live query.
///
/// Exactly one resolved active placement is required. This computed value may
/// drive an outline or availability callback, but it is never retained as the
/// Reply target.
private struct SavedListReplyTargetResolution: Equatable {

  let replyTarget: SavedListReplyTarget?
  let currentVaultID: VaultID
  let matchingActiveEdgeIDs: [JournalVault.CardEdge.TypedID]

  init(
    replyTarget: SavedListReplyTarget?,
    currentVaultID: VaultID,
    edges: [JournalVault.CardEdge]
  ) {
    self.replyTarget = replyTarget
    self.currentVaultID = currentVaultID
    matchingActiveEdgeIDs = edges.compactMap { edge in
      guard let replyTarget,
        replyTarget.vaultID == currentVaultID,
        edge.deletedAt == nil,
        edge.card?.typedID == replyTarget.cardID
      else {
        return nil
      }
      return edge.typedID
    }
    .sorted { $0.raw.uuidString < $1.raw.uuidString }
  }

  var edgeID: JournalVault.CardEdge.TypedID? {
    guard replyTarget != nil, matchingActiveEdgeIDs.count == 1 else { return nil }
    return matchingActiveEdgeIDs[0]
  }

  /// Finds the target's current active root without carrying topology into
  /// `SavedListReplyTarget` or its UI request.
  func ownerRootEdgeID(
    in roots: [JournalVault.CardEdge]
  ) -> JournalVault.CardEdge.TypedID? {
    guard let edgeID else { return nil }
    return roots.first { root in
      VaultSavedListTreeTraversal.containsVisiblePlacement(
        edgeID: edgeID,
        in: root,
        selectedContentKind: nil
      )
    }?.typedID
  }

  var isAvailable: Bool {
    replyTarget == nil || edgeID != nil
  }
}

/// Reports whether the detached Reply Card has one active placement in the
/// selected Vault, independently of Home's active content filter.
private struct SavedListReplyTargetAvailabilityReporter: View {

  let resolution: SavedListReplyTargetResolution
  let onAvailabilityChange: @MainActor (Bool) -> Void

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .onChange(of: resolution, initial: true) { _, resolution in
        onAvailabilityChange(resolution.isAvailable)
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

/// Reports whether the detached saved-card target still exists, independently
/// of Home's current filter and lazy row materialization.
private struct SavedListEditTargetAvailabilityReporter: View {

  let editTargetCardID: JournalVault.Card.TypedID?
  let allCardIDs: Set<JournalVault.Card.TypedID>
  let onAvailabilityChange: @MainActor (Bool) -> Void

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .onChange(of: observation, initial: true) { _, observation in
        onAvailabilityChange(observation.isAvailable)
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }

  private var observation: SavedListEditTargetAvailabilityObservation {
    SavedListEditTargetAvailabilityObservation(
      editTargetCardID: editTargetCardID,
      allCardIDs: allCardIDs
    )
  }
}

/// Equatable availability input for one saved-entry edit target.
private struct SavedListEditTargetAvailabilityObservation: Equatable {

  let editTargetCardID: JournalVault.Card.TypedID?
  let allCardIDs: Set<JournalVault.Card.TypedID>

  var isAvailable: Bool {
    guard let editTargetCardID else { return true }
    return allCardIDs.contains(editTargetCardID)
  }
}

/// Native single-selection menu for the content types that can appear on Home.
private struct VaultSavedListContentFilterMenu: View {

  @Binding var selection: JournalVault.Card.Kind?
  @Environment(\.appPalette) var palette

  var body: some View {
    Menu {
      Picker("Filter Entries", selection: $selection) {
        Label("All Entries", systemImage: "square.stack.3d.up")
          .tag(JournalVault.Card.Kind?.none)

        ForEach(filterableKinds, id: \.self) { kind in
          Label {
            Text(kind.vaultListDisplayTitle)
          } icon: {
            Image(systemName: kind.vaultListSymbolName)
          }
          .tag(Optional(kind))
        }
      }
      .pickerStyle(.inline)
      .tint(palette.onPrimaryContainer)
    } label: {
      Label("Filter Entries", systemImage: filterSymbolName)
        .labelStyle(.iconOnly)
    }
    .tint(isSelectionEnabled ? palette.tint : palette.onPrimaryContainer)
    .accessibilityLabel("Filter Entries")
    .accessibilityValue(accessibilityValue)
  }

  private var filterableKinds: [JournalVault.Card.Kind] {
    JournalVault.Card.Kind.allCases.filter(\.isAvailableInSavedListFilter)
  }

  private var isSelectionEnabled: Bool {
    selection != nil
  }

  private var filterSymbolName: String {
    selection == nil
      ? "line.3.horizontal.decrease.circle"
      : "line.3.horizontal.decrease.circle.fill"
  }

  private var accessibilityValue: Text {
    if let selection {
      Text(selection.vaultListDisplayTitle)
    } else {
      Text("All Entries")
    }
  }
}

/// Empty-state projection that distinguishes an empty vault from an empty
/// filter result while preserving an explicit path back to the complete list.
private struct VaultSavedListEmptyState: View {

  let hasAnyRootEntries: Bool
  let selectedContentKind: JournalVault.Card.Kind?
  let onStartEntry: (@MainActor @Sendable (EmptyVaultEntryStart) -> Void)?
  let onShowAllEntries: @MainActor @Sendable () -> Void

  var body: some View {
    if hasAnyRootEntries, let selectedContentKind {
      ContentUnavailableView {
        Label(
          "No Matching Entries",
          systemImage: selectedContentKind.vaultListSymbolName
        )
      } description: {
        Text("This vault has no entries of the selected content type.")
      } actions: {
        Button("Show All Entries", action: onShowAllEntries)
      }
      .containerRelativeFrame(.vertical)
    } else {
      EmptyVaultStartView(onStartEntry: onStartEntry)
    }
  }
}

extension JournalVault.Card.Kind {

  /// Whether users can intentionally author or import this type and therefore
  /// select it from Home's content filter.
  fileprivate var isAvailableInSavedListFilter: Bool {
    switch self {
    case .text, .todo, .link, .file, .photo, .video, .livePhoto, .audio,
      .suggestion, .doodle, .bauhaus:
      true
    case .unknown:
      false
    @unknown default:
      false
    }
  }
}

/// One presentation of the generated share-preview sheet.
private struct EntrySharePreviewPresentation: Identifiable {
  let id = UUID()
  let snapshot: EntryShareSnapshot
  let palette: Palette
}

// MARK: - Layout

private let savedListPadding: CGFloat = 16
/// Extra lead-in above each day header in the saved-list stream.
private let daySectionTopSpacing: CGFloat = 16
