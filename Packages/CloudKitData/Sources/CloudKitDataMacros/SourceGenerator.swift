import SwiftSyntax

func generatedMembers(
  for declaration: ClassDeclSyntax,
  recordType: ParsedStringLiteral,
  zoneDomain: ParsedStringLiteral,
  model: ParsedModel
) -> [DeclSyntax] {
  guard let identity = model.identity else { return [] }

  let access = generatedAccessPrefix(for: declaration)
  let className = declaration.name.trimmed.description
  return [
    DeclSyntax(
      stringLiteral: registrationSource(
        access: access,
        className: className,
        recordType: recordType,
        zoneDomain: zoneDomain,
        identity: identity,
        fields: model.fields,
        relationships: model.relationships,
        assets: model.assets
      )
    ),
    DeclSyntax(
      stringLiteral: decodedValuesSource(identity: identity, fields: model.wireFields)
    ),
    DeclSyntax(
      stringLiteral: decodingSource(identity: identity, fields: model.wireFields)
    ),
    DeclSyntax(
      stringLiteral: materializationSource(
        identity: identity,
        fields: model.wireFields,
        defaultedProperties: model.defaultedProperties
      )
    ),
    DeclSyntax(
      stringLiteral: snapshotEncodingSource(identity: identity, fields: model.wireFields)
    ),
    DeclSyntax(
      stringLiteral: mergeSource(identity: identity, fields: model.wireFields)
    ),
  ]
}

private func registrationSource(
  access: String,
  className: String,
  recordType: ParsedStringLiteral,
  zoneDomain: ParsedStringLiteral,
  identity: ParsedProperty,
  fields: [ParsedField],
  relationships: [ParsedRelationship],
  assets: [ParsedAsset]
) -> String {
  let fieldDescriptors = fields.map { field in
    let key = field.key.source
    return
      "CloudKitData.CloudFieldDescriptor(key: \(key), kind: .\(field.baseType.rawValue), isOptional: \(field.isOptional))"
  }
  let fieldsSource = arraySource(fieldDescriptors, indentBy: 8)
  let relationshipDescriptors = relationships.map(relationshipDescriptorSource)
  let relationshipDescriptorsSource = arraySource(
    relationshipDescriptors,
    indentBy: 8
  )
  let relationshipRegistrations = relationships.map { relationship in
    relationshipRegistrationSource(
      className: className,
      relationship: relationship
    )
  }
  let relationshipRegistrationsSource = arraySource(
    relationshipRegistrations,
    indentBy: 6
  )
  let assetDescriptors = assets.map { asset in
    "CloudKitData.CloudAssetDescriptor(key: \(asset.key.source), propertyName: \"\(asset.nameSource)\")"
  }
  let assetDescriptorsSource = arraySource(assetDescriptors, indentBy: 8)
  let assetRegistrations = assets.map { asset in
    """
    CloudKitData.CloudAssetRegistration(
      sourceModelType: \(className).self,
      descriptor: CloudKitData.CloudAssetDescriptor(
        key: \(asset.key.source),
        propertyName: "\(asset.nameSource)"
      ),
      slot: \\\(className).\(asset.nameSource)
    )
    """
  }
  let assetRegistrationsSource = arraySource(assetRegistrations, indentBy: 6)

  return """
    /// The generated schema and primitive mapping operations for this model.
    \(access)static var cloudModelRegistration: CloudKitData.CloudModelRegistration {
      CloudKitData.CloudModelRegistration(
        modelType: \(className).self,
        descriptor: CloudKitData.CloudModelDescriptor(
          recordType: \(recordType.source),
          zoneDomain: \(zoneDomain.source),
          recordNameKind: .\(identity.baseType.rawValue),
          fields: \(fieldsSource),
          relationships: \(relationshipDescriptorsSource),
          assets: \(assetDescriptorsSource)
        ),
        relationships: \(relationshipRegistrationsSource),
        assets: \(assetRegistrationsSource),
        fetch: { recordName, context in
    \(indent(fetchSource(className: className, identity: identity), by: 6))
        },
        makeSnapshot: { model in
          model._cloudRecordSnapshot()
        },
        applySnapshot: { model, snapshot in
          try model._applyCloudRecordSnapshot(snapshot)
        },
        materialize: { snapshot in
          try \(className)(_cloudRecordSnapshot: snapshot)
        }
      )
    }
    """
}

private func relationshipDescriptorSource(
  _ relationship: ParsedRelationship
) -> String {
  """
  CloudKitData.CloudRelationshipDescriptor(
  \(indent(relationshipDescriptorArgumentsSource(relationship), by: 2))
  )
  """
}

private func relationshipRegistrationSource(
  className: String,
  relationship: ParsedRelationship
) -> String {
  """
  CloudKitData.CloudRelationshipRegistration(
    sourceModelType: \(className).self,
    targetModelType: \(relationship.targetTypeSource).self,
    descriptor: CloudKitData.CloudRelationshipDescriptor(
  \(indent(relationshipDescriptorArgumentsSource(relationship), by: 4))
    ),
    targetRecordName: { source in source.\(relationship.field.nameSource) },
    local: \(relationship.localKeyPathSource)
  )
  """
}

private func relationshipDescriptorArgumentsSource(
  _ relationship: ParsedRelationship
) -> String {
  """
  key: \(relationship.field.key.source),
  targetModelType: \(relationship.targetTypeSource).self,
  localPropertyName: "\(relationship.localPropertyName)",
  storage: .recordName,
  requirement: .\(relationship.requirement.rawValue),
  isOptional: \(relationship.field.isOptional)
  """
}

private func fetchSource(
  className: String,
  identity: ParsedProperty
) -> String {
  let identitySource: String
  switch identity.baseType {
  case .uuid:
    identitySource = """
      guard let _cloudIdentity = Foundation.UUID(uuidString: recordName) else {
        throw CloudKitData.CloudRecordSnapshotError.invalidRecordName(recordName)
      }
      """
  case .string:
    identitySource = "let _cloudIdentity = recordName"
  case .bool, .int, .int64, .double, .date, .data:
    identitySource = ""
  }

  return """
    \(identitySource)
    var descriptor = SwiftData.FetchDescriptor<\(className)>(
      predicate: #Predicate<\(className)> { model in
        model.\(identity.nameSource) == _cloudIdentity
      }
    )
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
    """
}

private func decodedValuesSource(
  identity: ParsedProperty,
  fields: [ParsedField]
) -> String {
  let properties =
    ["let \(identity.nameSource): \(identity.typeSource)"]
    + fields.map { field in
      "let \(field.nameSource): \(field.typeSource)"
    }
  return """
    private struct _CloudDecodedValues {
    \(indent(properties.joined(separator: "\n"), by: 2))
    }
    """
}

private func decodingSource(
  identity: ParsedProperty,
  fields: [ParsedField]
) -> String {
  let identitySource: String
  switch identity.baseType {
  case .uuid:
    identitySource = """
      guard let _cloudIdentity = Foundation.UUID(uuidString: snapshot.recordName) else {
        throw CloudKitData.CloudRecordSnapshotError.invalidRecordName(snapshot.recordName)
      }
      """
  case .string:
    identitySource = "let _cloudIdentity = snapshot.recordName"
  case .bool, .int, .int64, .double, .date, .data:
    identitySource = ""
  }

  let fieldSources = fields.enumerated().map { index, field in
    decodedFieldSource(index: index, field: field)
  }
  let arguments =
    ["\(identity.nameSource): _cloudIdentity"]
    + fields.enumerated().map { index, field in
      "\(field.nameSource): _cloudField\(index)"
    }

  return """
    private static func _decodeCloudRecordSnapshot(
      _ snapshot: CloudKitData.CloudRecordSnapshot
    ) throws -> _CloudDecodedValues {
    \(indent(identitySource, by: 2))
    \(indent(fieldSources.joined(separator: "\n"), by: 2))
      return _CloudDecodedValues(
    \(indent(arguments.joined(separator: ",\n"), by: 4))
      )
    }
    """
}

private func decodedFieldSource(index: Int, field: ParsedField) -> String {
  let key = field.key.source
  let expected = field.baseType.rawValue
  if field.isOptional {
    return """
      let _cloudField\(index): \(field.typeSource)
      if let _cloudValue\(index) = snapshot.fields[\(key)] {
        guard case .\(expected)(let _cloudDecodedValue\(index)) = _cloudValue\(index) else {
          throw CloudKitData.CloudRecordSnapshotError.missingOrInvalidField(
            key: \(key),
            expected: .\(expected)
          )
        }
        _cloudField\(index) = _cloudDecodedValue\(index)
      } else {
        _cloudField\(index) = nil
      }
      """
  }

  return """
    guard let _cloudValue\(index) = snapshot.fields[\(key)] else {
      throw CloudKitData.CloudRecordSnapshotError.missingOrInvalidField(
        key: \(key),
        expected: .\(expected)
      )
    }
    guard case .\(expected)(let _cloudField\(index)) = _cloudValue\(index) else {
      throw CloudKitData.CloudRecordSnapshotError.missingOrInvalidField(
        key: \(key),
        expected: .\(expected)
      )
    }
    """
}

private func materializationSource(
  identity: ParsedProperty,
  fields: [ParsedField],
  defaultedProperties: [DefaultedProperty]
) -> String {
  let decodedAssignments =
    [
      "self.\(identity.nameSource) = values.\(identity.nameSource)"
    ]
    + fields.map { field in
      "self.\(field.nameSource) = values.\(field.nameSource)"
    }
  let defaultAssignments = defaultedProperties.map { property in
    "self.\(property.nameSource) = \(property.expressionSource)"
  }

  return """
    private init(
      _cloudRecordSnapshot snapshot: CloudKitData.CloudRecordSnapshot
    ) throws {
      let values = try Self._decodeCloudRecordSnapshot(snapshot)
    \(indent((decodedAssignments + defaultAssignments).joined(separator: "\n"), by: 2))
    }
    """
}

private func snapshotEncodingSource(
  identity: ParsedProperty,
  fields: [ParsedField]
) -> String {
  let recordName: String
  switch identity.baseType {
  case .uuid:
    recordName = "self.\(identity.nameSource).uuidString"
  case .string:
    recordName = "self.\(identity.nameSource)"
  case .bool, .int, .int64, .double, .date, .data:
    recordName = "\"\""
  }

  let assignments = fields.map { field -> String in
    let key = field.key.source
    let value = "CloudKitData.CloudPrimitiveValue.\(field.baseType.rawValue)"
    if field.isOptional {
      return """
        if let value = self.\(field.nameSource) {
          fields[\(key)] = \(value)(value)
        }
        """
    }
    return "fields[\(key)] = \(value)(self.\(field.nameSource))"
  }

  return """
    private func _cloudRecordSnapshot() -> CloudKitData.CloudRecordSnapshot {
      var fields: [String: CloudKitData.CloudPrimitiveValue] = [:]
    \(indent(assignments.joined(separator: "\n"), by: 2))
      return CloudKitData.CloudRecordSnapshot(
        recordName: \(recordName),
        fields: fields
      )
    }
    """
}

private func mergeSource(
  identity: ParsedProperty,
  fields: [ParsedField]
) -> String {
  let expectedRecordName: String
  switch identity.baseType {
  case .uuid:
    expectedRecordName = "self.\(identity.nameSource).uuidString"
  case .string:
    expectedRecordName = "self.\(identity.nameSource)"
  case .bool, .int, .int64, .double, .date, .data:
    expectedRecordName = "\"\""
  }
  let assignments = fields.map { field in
    "self.\(field.nameSource) = values.\(field.nameSource)"
  }

  return """
    private func _applyCloudRecordSnapshot(
      _ snapshot: CloudKitData.CloudRecordSnapshot
    ) throws {
      let expectedRecordName = \(expectedRecordName)
      guard snapshot.recordName == expectedRecordName else {
        throw CloudKitData.CloudRecordSnapshotError.recordNameMismatch(
          expected: expectedRecordName,
          actual: snapshot.recordName
        )
      }
      let values = try Self._decodeCloudRecordSnapshot(snapshot)
    \(indent(assignments.joined(separator: "\n"), by: 2))
    }
    """
}

private func generatedAccessPrefix(for declaration: ClassDeclSyntax) -> String {
  if declaration.modifiers.contains(where: {
    $0.name.tokenKind == .keyword(.public) || $0.name.tokenKind == .keyword(.open)
  }) {
    return "public "
  }
  if declaration.modifiers.contains(where: { $0.name.tokenKind == .keyword(.package) }) {
    return "package "
  }
  return ""
}

private func arraySource(_ elements: [String], indentBy spaces: Int) -> String {
  guard elements.isEmpty == false else { return "[]" }
  return """
    [
    \(indent(elements.joined(separator: ",\n"), by: spaces))
    \(String(repeating: " ", count: max(0, spaces - 2)))]
    """
}

private func indent(_ text: String, by spaces: Int) -> String {
  guard text.isEmpty == false else { return text }
  let prefix = String(repeating: " ", count: spaces)
  return
    text
    .split(separator: "\n", omittingEmptySubsequences: false)
    .map { prefix + $0 }
    .joined(separator: "\n")
}
