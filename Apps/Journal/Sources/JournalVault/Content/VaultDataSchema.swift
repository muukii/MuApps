import CloudKitData
import SwiftData

/// The single application-owned model declaration for one vault store.
///
/// The same ordered list produces both SwiftData persistence metadata and the
/// seven generated CloudKit model registrations. Local bookkeeping rows stay
/// in the SwiftData schema but do not become remote records because they do not
/// conform to ``CloudSyncedModel``.
public enum VaultDataSchema {

  /// Import-policy generation included in persisted transport state.
  ///
  /// Increment this when a released build must replay zone changes even though
  /// the generated wire fingerprint may be unchanged.
  public static let replayGeneration = 1

  /// Builds the validated, transport-neutral schema for the vault store.
  ///
  /// Construction is exposed as a throwing operation so tests and future
  /// runtime setup can report declaration mistakes without hiding them.
  public static func makeCloudDataSchema() throws -> CloudDataSchema {
    try CloudDataSchema(
      replayGeneration: replayGeneration,
      models: [
        VaultInfo.self,
        Card.self,
        CardEdge.self,
        Attachment.self,
        AttachmentResource.self,
        VaultActivity.self,
        VaultNotificationPulse.self,
        PendingSharedWithYouNotice.self,
        VaultRecordAuthor.self,
      ]
    )
  }

  /// SwiftData schema derived from ``makeCloudDataSchema()``.
  ///
  /// A failure here is a source-level application configuration defect: the
  /// same declaration is exercised by focused tests before the app is built.
  public static let swiftData: Schema = {
    do {
      return try makeCloudDataSchema().swiftDataSchema
    } catch {
      preconditionFailure("Invalid Tinycurve vault data schema: \(error)")
    }
  }()
}
