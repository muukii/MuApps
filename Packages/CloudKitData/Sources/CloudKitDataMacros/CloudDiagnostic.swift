import SwiftDiagnostics

struct CloudDiagnostic: DiagnosticMessage {
  let message: String
  let diagnosticID: MessageID
  let severity: DiagnosticSeverity = .error

  static let classOnly = CloudDiagnostic(
    message: "@CloudSynced can only be attached to a class",
    diagnosticID: .init(domain: "CloudKitData", id: "class-only")
  )

  static let finalClassRequired = CloudDiagnostic(
    message: "@CloudSynced requires a final class",
    diagnosticID: .init(domain: "CloudKitData", id: "final-class-required")
  )

  static let recordTypeRequired = CloudDiagnostic(
    message: "@CloudSynced requires recordType: with a string literal",
    diagnosticID: .init(domain: "CloudKitData", id: "record-type-required")
  )

  static let recordTypeLiteralRequired = CloudDiagnostic(
    message: "@CloudSynced recordType must be a string literal",
    diagnosticID: .init(domain: "CloudKitData", id: "record-type-literal-required")
  )

  static let emptyRecordType = CloudDiagnostic(
    message: "@CloudSynced recordType cannot be empty",
    diagnosticID: .init(domain: "CloudKitData", id: "empty-record-type")
  )

  static let missingIdentity = CloudDiagnostic(
    message: "@CloudSynced requires exactly one @CloudRecordName property",
    diagnosticID: .init(domain: "CloudKitData", id: "missing-identity")
  )

  static let duplicateIdentity = CloudDiagnostic(
    message: "@CloudSynced allows only one @CloudRecordName property",
    diagnosticID: .init(domain: "CloudKitData", id: "duplicate-identity")
  )

  static let invalidIdentityType = CloudDiagnostic(
    message: "@CloudRecordName must be a nonoptional UUID or String",
    diagnosticID: .init(domain: "CloudKitData", id: "invalid-identity-type")
  )

  static let invalidIdentityArguments = CloudDiagnostic(
    message: "@CloudRecordName does not accept arguments",
    diagnosticID: .init(domain: "CloudKitData", id: "invalid-identity-arguments")
  )

  static let invalidLocalArguments = CloudDiagnostic(
    message: "@CloudLocal does not accept arguments",
    diagnosticID: .init(domain: "CloudKitData", id: "invalid-local-arguments")
  )

  static let invalidFieldArguments = CloudDiagnostic(
    message: "@CloudField accepts exactly one unlabeled field-key literal and no codec",
    diagnosticID: .init(domain: "CloudKitData", id: "invalid-field-arguments")
  )

  static let fieldKeyLiteralRequired = CloudDiagnostic(
    message: "@CloudField key must be a string literal",
    diagnosticID: .init(domain: "CloudKitData", id: "field-key-literal-required")
  )

  static let emptyFieldKey = CloudDiagnostic(
    message: "@CloudField key cannot be empty",
    diagnosticID: .init(domain: "CloudKitData", id: "empty-field-key")
  )

  static let immutableProperty = CloudDiagnostic(
    message: "synchronized stored properties must be declared with var",
    diagnosticID: .init(domain: "CloudKitData", id: "immutable-property")
  )

  static func duplicateFieldKey(_ key: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message: "duplicate @CloudField key '\(key)'",
      diagnosticID: .init(domain: "CloudKitData", id: "duplicate-field-key")
    )
  }

  static func unsupportedType(_ type: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message: "@CloudField does not support stored type '\(type)'",
      diagnosticID: .init(domain: "CloudKitData", id: "unsupported-type")
    )
  }

  static func unclassified(_ name: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message: "persisted property '\(name)' must be explicitly classified",
      diagnosticID: .init(domain: "CloudKitData", id: "unclassified-property")
    )
  }

  static func multipleClassifications(_ name: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message: "persisted property '\(name)' has multiple synchronization classifications",
      diagnosticID: .init(domain: "CloudKitData", id: "multiple-classifications")
    )
  }

  static func defaultRequired(_ name: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message:
        "local, relationship, or transient property '\(name)' needs a source default for generated materialization",
      diagnosticID: .init(domain: "CloudKitData", id: "default-required")
    )
  }

  static func explicitTypeRequired(_ name: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message: "stored property '\(name)' needs an explicit type annotation",
      diagnosticID: .init(domain: "CloudKitData", id: "explicit-type-required")
    )
  }

  static func computedCloudField(_ name: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message: "computed property '\(name)' cannot be a Cloud field",
      diagnosticID: .init(domain: "CloudKitData", id: "computed-cloud-field")
    )
  }

  static func computedIdentity(_ name: String) -> CloudDiagnostic {
    CloudDiagnostic(
      message: "computed property '\(name)' cannot be the Cloud record name",
      diagnosticID: .init(domain: "CloudKitData", id: "computed-identity")
    )
  }
}
