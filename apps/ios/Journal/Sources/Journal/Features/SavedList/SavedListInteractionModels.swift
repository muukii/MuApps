import Foundation
import JournalVault
import TypedIdentifier

/// A detached Reply target selected from one live card.
///
/// Reply selection is explicit UI state. It never retains a live SwiftData
/// model and is never inferred from navigation or from whichever tree node is
/// currently visible. Tree placement and root identity are deliberately
/// resolved from `cardID` when an action needs the current topology.
nonisolated struct SavedListReplyTarget: Equatable, Sendable {

  /// Vault that owned the selected card when the user chose Reply.
  let vaultID: VaultID

  /// Stable authored-card identity that owns Reply selection and its draft.
  let cardID: JournalVault.Card.TypedID

  /// Detached display fallback for identifying an unavailable target.
  ///
  /// A live Card can supply its current presentation. This small snapshot is
  /// retained only because deletion or unresolved sync state can remove that
  /// Card precisely when the composer must explain why posting is disabled.
  let displaySummary: String
}

/// One explicit request to reveal a detached Reply target in Home.
///
/// The per-tap `id` keeps repeated presses on the same Reply target distinct.
/// It carries only the value-based target, leaving current placement and scroll
/// geometry to the live Home query that owns those concerns.
nonisolated struct SavedListReplyTargetRevealRequest: Equatable, Sendable {

  /// Identity for one user-initiated reveal action.
  let id: UUID

  /// The Reply Card that Home should resolve from its live tree.
  let target: SavedListReplyTarget

  init(target: SavedListReplyTarget) {
    id = UUID()
    self.target = target
  }

  /// Converts a current placement lookup into a reusable Home scroll request.
  ///
  /// A request waits for a live query to resolve the Card's unique placement.
  /// It never falls back to a cached edge, so reparenting or virtualization
  /// cannot redirect a tap to an older tree position.
  func resolution(
    currentVaultID: VaultID,
    targetEdgeID: JournalVault.CardEdge.TypedID?,
    ownerRootEdgeID: JournalVault.CardEdge.TypedID?
  ) -> SavedListReplyTargetRevealResolution {
    guard target.vaultID == currentVaultID else {
      return .consume(id)
    }
    guard let targetEdgeID else {
      return .waitForTarget(id)
    }
    guard let ownerRootEdgeID else {
      return .consume(id)
    }
    return .issue(
      id,
      SavedListScrollRequest(
        ownerRootEdgeID: ownerRootEdgeID,
        targetEdgeID: targetEdgeID
      )
    )
  }
}

/// Query-derived next action for a Replying-indicator tap.
///
/// The request identity stays in each case so another tap on the same target
/// starts a new SwiftUI task instead of being coalesced with the prior action.
nonisolated enum SavedListReplyTargetRevealResolution: Equatable, Sendable {
  case waitForTarget(UUID)
  case issue(UUID, SavedListScrollRequest)
  case consume(UUID)
}

/// One post-success reveal owned by Home's vertical scroll surface.
nonisolated struct SavedListScrollRequest: Equatable, Sendable {

  /// Root row that Home must materialize before a descendant can be revealed.
  let ownerRootEdgeID: JournalVault.CardEdge.TypedID

  /// Newly created root or Reply child that should become visible.
  let targetEdgeID: JournalVault.CardEdge.TypedID

  /// Resolves the next deterministic step from query, live-tree reachability,
  /// and layout availability without performing a SwiftUI side effect itself.
  func resolution(
    allEdgeIDs: Set<JournalVault.CardEdge.TypedID>,
    visibleRootEdgeIDs: Set<JournalVault.CardEdge.TypedID>,
    targetIsVisibleInOwnerRoot: Bool,
    renderedEdgeIDs: Set<JournalVault.CardEdge.TypedID>
  ) -> SavedListScrollResolution {
    guard allEdgeIDs.contains(targetEdgeID) else {
      return .waitForQuery
    }
    guard visibleRootEdgeIDs.contains(ownerRootEdgeID) else {
      return .consumeWithoutScrolling
    }
    guard targetIsVisibleInOwnerRoot else {
      return .consumeWithoutScrolling
    }
    guard renderedEdgeIDs.contains(targetEdgeID) else {
      return .materializeOwnerRoot(ownerRootEdgeID)
    }

    if ownerRootEdgeID == targetEdgeID {
      return .revealRoot(targetEdgeID)
    }
    return .revealReply(targetEdgeID)
  }
}

/// A pure scroll decision consumed by the Home `ScrollViewReader` coordinator.
nonisolated enum SavedListScrollResolution: Equatable, Sendable {
  case waitForQuery
  case materializeOwnerRoot(JournalVault.CardEdge.TypedID)
  case revealRoot(JournalVault.CardEdge.TypedID)
  case revealReply(JournalVault.CardEdge.TypedID)
  case consumeWithoutScrolling
}
