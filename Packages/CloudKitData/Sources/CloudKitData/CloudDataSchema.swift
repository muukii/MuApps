import Foundation
import SwiftData

/// One model list that produces both the SwiftData schema and generated wire
/// registrations.
///
/// The listed concrete models are supplied by the consuming application's
/// first-party module; this package defines no application model classes.
public struct CloudDataSchema {
  /// Application-owned model types in deterministic consumer-provided order.
  public let modelTypes: [any PersistentModel.Type]

  /// Registrations in deterministic consumer-provided order.
  public let registrations: [CloudModelRegistration]

  /// The matching SwiftData schema built from the same model list.
  public let swiftDataSchema: Schema

  /// Explicit import-behavior generation used to invalidate transport tokens.
  ///
  /// This remains independent of the generated wire fingerprint because an
  /// import policy can change while the record fields stay identical.
  public let replayGeneration: Int

  /// A deterministic fingerprint of record types, identities, and fields.
  public let wireSchemaFingerprint: String

  /// The SwiftData schema version supplied by the consumer.
  public let version: Schema.Version

  private let registrationsByRecordType: [String: CloudModelRegistration]

  public init(
    replayGeneration: Int = 1,
    models: [any PersistentModel.Type],
    version: Schema.Version = .init(1, 0, 0)
  ) throws {
    guard replayGeneration >= 0 else {
      throw CloudDataSchemaError.invalidReplayGeneration(replayGeneration)
    }

    var registrations: [CloudModelRegistration] = []
    var modelIdentifiers = Set<ObjectIdentifier>()
    var registrationsByRecordType: [String: CloudModelRegistration] = [:]

    for model in models {
      let modelIdentifier = ObjectIdentifier(model)
      guard modelIdentifiers.insert(modelIdentifier).inserted else {
        throw CloudDataSchemaError.duplicateModelType(
          String(reflecting: model)
        )
      }
      if let synchronizedModel = model as? any CloudSyncedModel.Type {
        let registration = synchronizedModel.cloudModelRegistration
        guard ObjectIdentifier(registration.modelType) == modelIdentifier else {
          throw CloudDataSchemaError.registrationModelTypeMismatch(
            listed: String(reflecting: model),
            registered: String(reflecting: registration.modelType)
          )
        }
        registrations.append(registration)
      }
    }

    for registration in registrations {
      let descriptor = registration.descriptor
      guard descriptor.recordType.isEmpty == false else {
        throw CloudDataSchemaError.emptyRecordType(
          modelType: String(reflecting: registration.modelType)
        )
      }
      guard registrationsByRecordType[descriptor.recordType] == nil else {
        throw CloudDataSchemaError.duplicateRecordType(descriptor.recordType)
      }

      var fieldKeys = Set<String>()
      for field in descriptor.fields {
        guard field.key.isEmpty == false else {
          throw CloudDataSchemaError.emptyFieldKey(recordType: descriptor.recordType)
        }
        guard fieldKeys.insert(field.key).inserted else {
          throw CloudDataSchemaError.duplicateFieldKey(
            recordType: descriptor.recordType,
            key: field.key
          )
        }
      }

      registrationsByRecordType[descriptor.recordType] = registration
    }

    self.modelTypes = models
    self.registrations = registrations
    self.swiftDataSchema = Schema(
      models,
      version: version
    )
    self.replayGeneration = replayGeneration
    self.wireSchemaFingerprint = Self.makeWireSchemaFingerprint(
      registrations: registrations
    )
    self.version = version
    self.registrationsByRecordType = registrationsByRecordType
  }

  /// Returns the generated registration for a stable remote record type.
  public func registration(
    forRecordType recordType: String
  ) -> CloudModelRegistration? {
    registrationsByRecordType[recordType]
  }

  private static func makeWireSchemaFingerprint(
    registrations: [CloudModelRegistration]
  ) -> String {
    let manifest =
      registrations
      .map(\.descriptor)
      .sorted { $0.recordType < $1.recordType }
      .map { descriptor in
        let fields = descriptor.fields
          .sorted { $0.key < $1.key }
          .map { field in
            "\(field.key):\(field.kind.rawValue):\(field.isOptional ? "optional" : "required")"
          }
          .joined(separator: ",")
        return
          "\(descriptor.recordType)|\(descriptor.recordNameKind.rawValue)|\(fields)"
      }
      .joined(separator: "\n")

    // FNV-1a is used for deterministic compatibility identity, not security.
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in manifest.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    let hexadecimal = String(hash, radix: 16, uppercase: false)
    return String(repeating: "0", count: max(0, 16 - hexadecimal.count)) + hexadecimal
  }
}

/// Structural schema errors that remain validated even for manually-created
/// registrations.
public enum CloudDataSchemaError: Error, Sendable, Equatable {
  /// Replay generations are monotonic nonnegative compatibility values.
  case invalidReplayGeneration(Int)

  /// The same concrete SwiftData model type appears more than once.
  case duplicateModelType(String)

  /// A manually-authored conformance registered operations for another type.
  case registrationModelTypeMismatch(listed: String, registered: String)

  /// A registration contains an empty record type.
  case emptyRecordType(modelType: String)

  /// Two synchronized model types use the same stable record type.
  case duplicateRecordType(String)

  /// A generated or manually-created field descriptor has an empty key.
  case emptyFieldKey(recordType: String)

  /// Two fields in one record manifest use the same stable key.
  case duplicateFieldKey(recordType: String, key: String)
}
