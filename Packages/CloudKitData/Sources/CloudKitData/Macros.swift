/// Declares an application-owned SwiftData model as one synchronized record
/// type.
///
/// The macro reads only source-written properties. It generates immutable
/// schema metadata and private primitive mapping helpers without replacing
/// SwiftData's storage or accessors.
@attached(
  member,
  names:
    named(cloudModelRegistration),
  named(_CloudDecodedValues),
  named(_decodeCloudRecordSnapshot(_:)),
  named(init(_cloudRecordSnapshot:)),
  named(_cloudRecordSnapshot()),
  named(_applyCloudRecordSnapshot(_:))
)
@attached(extension, conformances: CloudSyncedModel)
public macro CloudSynced(recordType: StaticString) =
  #externalMacro(
    module: "CloudKitDataMacros",
    type: "CloudSyncedMacro"
  )

/// Marks a primitive stored property as one synchronized user field.
///
/// The stable field key is always explicit and must be a string literal. This
/// marker generates no accessor or backing storage.
@attached(peer)
public macro CloudField(_ key: StaticString) =
  #externalMacro(
    module: "CloudKitDataMacros",
    type: "CloudMarkerMacro"
  )

/// Marks the stored UUID or String used as the remote record name.
///
/// Record identity is not duplicated into the user-field dictionary. This
/// marker generates no accessor or backing storage.
@attached(peer)
public macro CloudRecordName() =
  #externalMacro(
    module: "CloudKitDataMacros",
    type: "CloudMarkerMacro"
  )

/// Marks a SwiftData-persisted property that is intentionally local-only.
///
/// A source default is required so generated remote materialization can
/// initialize the property without adding an application-specific factory.
@attached(peer)
public macro CloudLocal() =
  #externalMacro(
    module: "CloudKitDataMacros",
    type: "CloudMarkerMacro"
  )
