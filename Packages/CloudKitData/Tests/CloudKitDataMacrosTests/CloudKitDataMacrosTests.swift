import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
import XCTest

#if canImport(CloudKitDataMacros)
  import CloudKitDataMacros

  private let testMacros: [String: Macro.Type] = [
    "CloudField": CloudMarkerMacro.self,
    "CloudLocal": CloudMarkerMacro.self,
    "CloudRecordName": CloudMarkerMacro.self,
    "CloudSynced": CloudSyncedMacro.self,
  ]
#endif

final class CloudKitDataMacrosTests: XCTestCase {
  func testMinimalModelExpansion() throws {
    #if canImport(CloudKitDataMacros)
      assertMacroExpansion(
        """
        @CloudSynced(recordType: "Note")
        public final class Note {
          @CloudRecordName
          public var id: UUID

          @CloudField("title")
          public var title: String

          @CloudLocal
          public var isSelected: Bool = false
        }
        """,
        expandedSource: """
          public final class Note {
            public var id: UUID
            public var title: String
            public var isSelected: Bool = false

            /// The generated schema and primitive mapping operations for this model.
            public static var cloudModelRegistration: CloudKitData.CloudModelRegistration {
              CloudKitData.CloudModelRegistration(
                modelType: Note.self,
                descriptor: CloudKitData.CloudModelDescriptor(
                  recordType: "Note",
                  recordNameKind: .uuid,
                  fields: [
                    CloudKitData.CloudFieldDescriptor(key: "title", kind: .string, isOptional: false)
                  ]
                ),
                fetch: { recordName, context in
                  guard let _cloudIdentity = Foundation.UUID(uuidString: recordName) else {
                    throw CloudKitData.CloudRecordSnapshotError.invalidRecordName(recordName)
                  }
                  var descriptor = SwiftData.FetchDescriptor<Note>(
                    predicate: #Predicate<Note> { model in
                      model.id == _cloudIdentity
                    }
                  )
                  descriptor.fetchLimit = 1
                  return try context.fetch(descriptor).first
                },
                makeSnapshot: { model in
                  model._cloudRecordSnapshot()
                },
                applySnapshot: { model, snapshot in
                  try model._applyCloudRecordSnapshot(snapshot)
                },
                materialize: { snapshot in
                  try Note(_cloudRecordSnapshot: snapshot)
                }
              )
            }

            private struct _CloudDecodedValues {
              let id: UUID
              let title: String
            }

            private static func _decodeCloudRecordSnapshot(
              _ snapshot: CloudKitData.CloudRecordSnapshot
            ) throws -> _CloudDecodedValues {
              guard let _cloudIdentity = Foundation.UUID(uuidString: snapshot.recordName) else {
                throw CloudKitData.CloudRecordSnapshotError.invalidRecordName(snapshot.recordName)
              }
              guard let _cloudValue0 = snapshot.fields["title"] else {
                throw CloudKitData.CloudRecordSnapshotError.missingOrInvalidField(
                  key: "title",
                  expected: .string
                )
              }
              guard case .string(let _cloudField0) = _cloudValue0 else {
                throw CloudKitData.CloudRecordSnapshotError.missingOrInvalidField(
                  key: "title",
                  expected: .string
                )
              }
              return _CloudDecodedValues(
                id: _cloudIdentity,
                title: _cloudField0
              )
            }

            private init(
              _cloudRecordSnapshot snapshot: CloudKitData.CloudRecordSnapshot
            ) throws {
              let values = try Self._decodeCloudRecordSnapshot(snapshot)
              self.id = values.id
              self.title = values.title
              self.isSelected = false
            }

            private func _cloudRecordSnapshot() -> CloudKitData.CloudRecordSnapshot {
              var fields: [String: CloudKitData.CloudPrimitiveValue] = [:]
              fields["title"] = CloudKitData.CloudPrimitiveValue.string(self.title)
              return CloudKitData.CloudRecordSnapshot(
                recordName: self.id.uuidString,
                fields: fields
              )
            }

            private func _applyCloudRecordSnapshot(
              _ snapshot: CloudKitData.CloudRecordSnapshot
            ) throws {
              let expectedRecordName = self.id.uuidString
              guard snapshot.recordName == expectedRecordName else {
                throw CloudKitData.CloudRecordSnapshotError.recordNameMismatch(
                  expected: expectedRecordName,
                  actual: snapshot.recordName
                )
              }
              let values = try Self._decodeCloudRecordSnapshot(snapshot)
              self.title = values.title
            }
          }

          extension Note: CloudKitData.CloudSyncedModel {
          }
          """,
        macros: testMacros,
        indentationWidth: .spaces(2)
      )
    #else
      throw XCTSkip("macros are only supported when running tests for the host platform")
    #endif
  }

  func testFocusedDiagnostics() throws {
    #if canImport(CloudKitDataMacros)
      assertMacroExpansion(
        """
        let key: StaticString = "value"

        @CloudSynced(recordType: "Broken")
        final class Broken {
          @CloudRecordName
          var id: UUID

          @CloudField(key)
          var custom: CustomValue

          @CloudField("duplicate")
          var first: String

          @CloudField("duplicate")
          var second: String

          var unclassified: String

          @CloudField("computed")
          var computed: String { "value" }
        }
        """,
        expandedSource: """
          let key: StaticString = "value"
          final class Broken {
            var id: UUID
            var custom: CustomValue
            var first: String
            var second: String

            var unclassified: String
            var computed: String { "value" }
          }
          """,
        diagnostics: [
          DiagnosticSpec(
            message: "@CloudField does not support stored type 'CustomValue'",
            line: 9,
            column: 15
          ),
          DiagnosticSpec(
            message: "duplicate @CloudField key 'duplicate'",
            line: 14,
            column: 3
          ),
          DiagnosticSpec(
            message: "persisted property 'unclassified' must be explicitly classified",
            line: 17,
            column: 3
          ),
          DiagnosticSpec(
            message: "computed property 'computed' cannot be a Cloud field",
            line: 19,
            column: 3
          ),
        ],
        macros: testMacros,
        indentationWidth: .spaces(2)
      )
    #else
      throw XCTSkip("macros are only supported when running tests for the host platform")
    #endif
  }

  func testLiteralAndCodecDiagnostics() throws {
    #if canImport(CloudKitDataMacros)
      assertMacroExpansion(
        """
        let recordType: StaticString = "Note"

        @CloudSynced(recordType: recordType)
        final class Note {
          @CloudRecordName
          var id: UUID

          @CloudField("title", codec: CustomCodec.self)
          var title: String
        }
        """,
        expandedSource: """
          let recordType: StaticString = "Note"
          final class Note {
            var id: UUID
            var title: String
          }
          """,
        diagnostics: [
          DiagnosticSpec(
            message: "@CloudSynced recordType must be a string literal",
            line: 3,
            column: 26
          ),
          DiagnosticSpec(
            message: "@CloudField accepts exactly one unlabeled field-key literal and no codec",
            line: 8,
            column: 3
          ),
        ],
        macros: testMacros,
        indentationWidth: .spaces(2)
      )
    #else
      throw XCTSkip("macros are only supported when running tests for the host platform")
    #endif
  }

  func testFieldKeyMustBeLiteral() throws {
    #if canImport(CloudKitDataMacros)
      assertMacroExpansion(
        """
        let key: StaticString = "value"

        @CloudSynced(recordType: "Literal")
        final class Literal {
          @CloudRecordName
          var id: UUID

          @CloudField(key)
          var value: String
        }
        """,
        expandedSource: """
          let key: StaticString = "value"
          final class Literal {
            var id: UUID
            var value: String
          }
          """,
        diagnostics: [
          DiagnosticSpec(
            message: "@CloudField key must be a string literal",
            line: 8,
            column: 15
          )
        ],
        macros: testMacros,
        indentationWidth: .spaces(2)
      )
    #else
      throw XCTSkip("macros are only supported when running tests for the host platform")
    #endif
  }

  func testIdentityAndLocalDefaultDiagnostics() throws {
    #if canImport(CloudKitDataMacros)
      assertMacroExpansion(
        """
        @CloudSynced(recordType: "Broken")
        final class Broken {
          @CloudField("uuid")
          var id: UUID

          @CloudLocal
          var cache: String
        }
        """,
        expandedSource: """
          final class Broken {
            var id: UUID
            var cache: String
          }
          """,
        diagnostics: [
          DiagnosticSpec(
            message: "@CloudField does not support stored type 'UUID'",
            line: 4,
            column: 11
          ),
          DiagnosticSpec(
            message:
              "local, relationship, or transient property 'cache' needs a source default for generated materialization",
            line: 7,
            column: 7
          ),
          DiagnosticSpec(
            message: "@CloudSynced requires exactly one @CloudRecordName property",
            line: 1,
            column: 1
          ),
        ],
        macros: testMacros,
        indentationWidth: .spaces(2)
      )
    #else
      throw XCTSkip("macros are only supported when running tests for the host platform")
    #endif
  }
}
