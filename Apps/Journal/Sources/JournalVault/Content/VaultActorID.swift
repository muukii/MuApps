import Foundation

/// Opaque CloudKit identity for a person who authored a Vault record.
///
/// The raw value supports identity comparison only. Presentation code resolves
/// it through the Vault's share participants instead of displaying it.
public struct VaultActorID: Hashable, RawRepresentable, Sendable {

  public let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }
}

/// Outcome of resolving the active CloudKit account's opaque actor identity.
///
/// The three states let the app clear identity after sign-out while retaining
/// a useful cache during a transient transport failure.
public enum VaultCurrentUserActorIDLookup: Equatable, Sendable {
  /// CloudKit returned the current account's user-record identity.
  case available(VaultActorID)

  /// No authenticated iCloud account is available for this container.
  case signedOut

  /// CloudKit could not answer yet, so callers may retain a prior value.
  case temporarilyUnavailable
}
