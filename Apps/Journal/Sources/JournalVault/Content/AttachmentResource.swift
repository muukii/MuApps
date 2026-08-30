import CloudKitData
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// One file-backed resource that belongs to an `Attachment`.
///
/// `Attachment` models the user-visible item; resources model the concrete
/// files that item needs. A Live Photo, for example, can keep one logical
/// attachment while storing separate still-image and paired-video resources.
///
/// The row stores domain metadata and a logical local file identity. CloudKit's
/// `CKAsset` remains a transport detail; the generated asset slot identifies
/// the field without storing a URL or transport object in SwiftData.
@Model
@CloudSynced(recordType: "AttachmentResource", zoneDomain: "vault")
public final class AttachmentResource {

  @Attribute(.unique)
  @CloudRecordName
  public var id: UUID

  /// Owning logical attachment.
  @Relationship
  public var attachment: Attachment? = nil

  /// Stable CloudKit record name used to resolve `attachment`.
  ///
  /// Kept module-private so app UI uses `attachment` /
  /// `Attachment.resources` as the model connection.
  @CloudRelationship(
    "attachmentID",
    target: Attachment.self,
    local: \AttachmentResource.attachment,
    requirement: .eventuallyRequired
  )
  var attachmentRecordName: String

  /// Raw role string as stored and synced. Read through `role`.
  @CloudField("role")
  public var roleRawValue: String

  /// Size of the local file in bytes, recorded when the file is staged.
  @CloudField("byteSize")
  public var byteSize: Int

  /// Uniform Type Identifier, MIME type, or other stable content-type string.
  @CloudField("contentType")
  public var contentType: String?

  /// Pixel width for image/video resources when known.
  @CloudField("pixelWidth")
  public var pixelWidth: Int?

  /// Pixel height for image/video resources when known.
  @CloudField("pixelHeight")
  public var pixelHeight: Int?

  /// Duration in seconds for video/audio resources when known.
  @CloudField("duration")
  public var duration: Double?

  /// Versioned Codable JSON describing the measured audio waveform.
  ///
  /// This is derived presentation data; the audio file remains the source of
  /// truth. It is optional for non-audio resources and records from older app
  /// versions.
  @CloudField("waveformData")
  public var waveformData: Data?

  /// Whether the resource contains HDR media.
  @CloudField("isHDR")
  public var isHDR: Bool

  /// Color space name, when the media pipeline can determine it.
  @CloudField("colorSpaceName")
  public var colorSpaceName: String?

  /// Local-only file availability revision.
  ///
  /// CloudKit record metadata can arrive before the asset file is present on
  /// disk. The sync layer increments this when the local file changes so SwiftUI
  /// can observe file availability through SwiftData instead of a side-channel
  /// notification.
  @CloudLocal
  public var localFileRevision: Int = 0

  @CloudField("createdAt")
  public var createdAt: Date

  /// Logical slot for the existing `file` CKAsset field.
  ///
  /// The value is stable across file-extension changes and is interpreted only
  /// by Tinycurve's consumer asset adapter. It is not a filesystem path.
  @CloudAsset("file")
  public var fileAsset: CloudAssetSlot {
    CloudAssetSlot(localIdentifier: "\(id.uuidString)/file")
  }

  public init(
    id: UUID = UUID(),
    attachmentID: UUID,
    role: Role,
    byteSize: Int = 0,
    contentType: String? = nil,
    pixelWidth: Int? = nil,
    pixelHeight: Int? = nil,
    duration: Double? = nil,
    waveformData: Data? = nil,
    isHDR: Bool = false,
    colorSpaceName: String? = nil,
    localFileRevision: Int = 0,
    createdAt: Date = Date()
  ) {
    self.id = id
    self.attachmentRecordName = attachmentID.uuidString
    self.roleRawValue = role.rawValue
    self.byteSize = byteSize
    self.contentType = contentType
    self.pixelWidth = pixelWidth
    self.pixelHeight = pixelHeight
    self.duration = duration
    self.waveformData = waveformData
    self.isHDR = isHDR
    self.colorSpaceName = colorSpaceName
    self.localFileRevision = localFileRevision
    self.createdAt = createdAt
  }
}

// MARK: - Relationships

extension AttachmentResource {

  /// Parsed repair identity for the required attachment relationship.
  var attachmentReferenceID: UUID? {
    UUID(uuidString: attachmentRecordName)
  }

  /// Stable id of the owning attachment.
  ///
  /// Reads from the repaired relationship when available and falls back to the
  /// sync reference while imports are still out of order.
  public var attachmentID: UUID {
    if let attachment {
      return attachment.id
    }
    guard let attachmentReferenceID else {
      preconditionFailure("AttachmentResource.attachmentRecordName must contain a UUID")
    }
    return attachmentReferenceID
  }

  func setAttachmentReferenceID(_ id: UUID) {
    attachmentRecordName = id.uuidString
    if attachment?.id != id {
      attachment = nil
    }
  }

  func connect(to attachment: Attachment) {
    attachmentRecordName = attachment.id.uuidString
    self.attachment = attachment
  }

  func noteLocalFileChange() {
    localFileRevision &+= 1
  }
}

// MARK: - Role

extension AttachmentResource {

  /// Meaning of a resource inside its logical attachment.
  ///
  /// Raw values are stable CloudKit payload values. Additive roles let newer
  /// builds attach richer media without changing the parent `Attachment` shape.
  public enum Role: String, Codable, Sendable, CaseIterable, Hashable {
    /// Original bytes of a generic imported file.
    case file

    /// Original still image for a photo attachment.
    case originalImage

    /// Still-image component of a Live Photo attachment.
    case stillImage

    /// Paired movie component of a Live Photo attachment.
    case pairedVideo

    /// Original video file for a video attachment.
    case originalVideo

    /// JSON authored value for vector/generated cards such as Doodle/Bauhaus.
    case authoredJSON

    /// Still image, artwork, poster, or icon copied from a selected suggestion.
    case suggestionImage

    /// Video file copied from a selected suggestion.
    case suggestionVideo

    /// Audio recording file.
    case audio

    /// A role this build does not recognize — synced from a newer app version.
    case unknown
  }

  /// Typed view over `roleRawValue`. Unrecognized raw values read as `.unknown`.
  public var role: Role {
    get { Role(rawValue: roleRawValue) ?? .unknown }
    set { roleRawValue = newValue.rawValue }
  }

  /// File name on disk.
  ///
  /// The CloudKit record name remains `id.uuidString`; the local asset file
  /// keeps a content-type-derived extension so file URL consumers such as
  /// AVFoundation can infer the media container reliably.
  public var fileName: String {
    guard let pathExtension else {
      return id.uuidString
    }

    return "\(id.uuidString).\(pathExtension)"
  }

  private var pathExtension: String? {
    guard let contentType else {
      return nil
    }

    if let identifierType = UTType(contentType),
      let filenameExtension = identifierType.preferredFilenameExtension
    {
      return filenameExtension
    }

    if let mimeType = UTType(mimeType: contentType),
      let filenameExtension = mimeType.preferredFilenameExtension
    {
      return filenameExtension
    }

    return nil
  }
}
