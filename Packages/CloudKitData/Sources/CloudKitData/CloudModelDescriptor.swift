/// The source type used to derive a stable remote record name.
public enum CloudRecordNameKind: String, Sendable, Hashable {
  /// Convert a UUID to and from its canonical string representation.
  case uuid

  /// Preserve an application-provided String identity verbatim.
  case string
}

/// An immutable description of one synchronized user field.
public struct CloudFieldDescriptor: Sendable, Hashable {
  /// The stable wire key stored by the remote record.
  public let key: String

  /// The closed primitive category accepted for the field.
  public let kind: CloudPrimitiveKind

  /// Whether an absent remote value maps to `nil` instead of a validation
  /// error.
  public let isOptional: Bool

  public init(key: String, kind: CloudPrimitiveKind, isOptional: Bool) {
    self.key = key
    self.kind = kind
    self.isOptional = isOptional
  }
}

/// An immutable generated manifest for one application-owned SwiftData model.
public struct CloudModelDescriptor: Sendable, Hashable {
  /// The stable remote record type.
  public let recordType: String

  /// The conversion rule used for the record identity property.
  public let recordNameKind: CloudRecordNameKind

  /// User fields in deterministic source declaration order.
  public let fields: [CloudFieldDescriptor]

  public init(
    recordType: String,
    recordNameKind: CloudRecordNameKind,
    fields: [CloudFieldDescriptor]
  ) {
    self.recordType = recordType
    self.recordNameKind = recordNameKind
    self.fields = fields
  }
}
