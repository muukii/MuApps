import SwiftParser
import SwiftSyntax

struct ParsedStringLiteral {
  let source: String
  let value: String
}

struct ParsedModel {
  let identity: ParsedProperty?
  let fields: [ParsedField]
  let defaultedProperties: [DefaultedProperty]
  let issues: [ModelIssue]
}

struct ParsedProperty {
  let nameSource: String
  let typeSource: String
  let baseType: PrimitiveType
  let isOptional: Bool
}

struct ParsedField {
  let property: ParsedProperty
  let key: ParsedStringLiteral

  var nameSource: String { property.nameSource }
  var typeSource: String { property.typeSource }
  var baseType: PrimitiveType { property.baseType }
  var isOptional: Bool { property.isOptional }
}

struct DefaultedProperty {
  let nameSource: String
  let expressionSource: String
}

struct ModelIssue {
  let node: Syntax
  let diagnostic: CloudDiagnostic
}

enum PrimitiveType: String {
  case string
  case bool
  case int
  case int64
  case double
  case date
  case data
  case uuid
}

enum MarkerKind {
  case cloudField
  case recordName
  case cloudLocal
  case relationship
  case transient
}

func parseRecordType(from attribute: AttributeSyntax) -> (
  literal: ParsedStringLiteral?,
  issues: [ModelIssue]
) {
  guard
    let arguments = attribute.arguments?.as(LabeledExprListSyntax.self),
    arguments.count == 1,
    let argument = arguments.first,
    argument.label?.text == "recordType"
  else {
    return (
      nil,
      [ModelIssue(node: Syntax(attribute), diagnostic: .recordTypeRequired)]
    )
  }

  guard let literal = parseStringLiteral(argument.expression) else {
    return (
      nil,
      [
        ModelIssue(
          node: Syntax(argument.expression),
          diagnostic: .recordTypeLiteralRequired
        )
      ]
    )
  }
  guard literal.value.isEmpty == false else {
    return (
      nil,
      [ModelIssue(node: Syntax(argument.expression), diagnostic: .emptyRecordType)]
    )
  }
  return (literal, [])
}

func parseModel(_ declaration: some DeclGroupSyntax) -> ParsedModel {
  var identity: ParsedProperty?
  var identityMarkerCount = 0
  var fields: [ParsedField] = []
  var defaultedProperties: [DefaultedProperty] = []
  var issues: [ModelIssue] = []
  var fieldKeys = Set<String>()

  for member in declaration.memberBlock.members {
    guard let variable = member.decl.as(VariableDeclSyntax.self) else { continue }
    guard !variable.modifiers.contains(where: { $0.name.tokenKind == .keyword(.static) }) else {
      continue
    }

    for binding in variable.bindings {
      guard let identifier = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier else {
        continue
      }

      let nameSource = binding.pattern.trimmed.description
      let displayName = identifier.text
      let markers = classificationMarkers(of: variable)
      guard markers.count <= 1 else {
        issues.append(
          ModelIssue(
            node: Syntax(variable),
            diagnostic: .multipleClassifications(displayName)
          )
        )
        continue
      }
      let marker = markers.first

      if binding.accessorBlock != nil {
        switch marker?.kind {
        case .cloudField:
          issues.append(
            ModelIssue(
              node: Syntax(variable),
              diagnostic: .computedCloudField(displayName)
            )
          )
        case .recordName:
          identityMarkerCount += 1
          issues.append(
            ModelIssue(
              node: Syntax(variable),
              diagnostic: .computedIdentity(displayName)
            )
          )
        case .cloudLocal, .relationship, .transient, nil:
          break
        }
        continue
      }

      guard let marker else {
        issues.append(
          ModelIssue(
            node: Syntax(variable),
            diagnostic: .unclassified(displayName)
          )
        )
        continue
      }

      if variable.bindingSpecifier.tokenKind == .keyword(.let) {
        issues.append(
          ModelIssue(node: Syntax(variable), diagnostic: .immutableProperty)
        )
        continue
      }

      switch marker.kind {
      case .cloudLocal, .relationship, .transient:
        if marker.kind == .cloudLocal, hasArguments(marker.attribute) {
          issues.append(
            ModelIssue(node: Syntax(marker.attribute), diagnostic: .invalidLocalArguments)
          )
          continue
        }
        guard let initializer = binding.initializer?.value.trimmed.description else {
          issues.append(
            ModelIssue(
              node: Syntax(binding),
              diagnostic: .defaultRequired(displayName)
            )
          )
          continue
        }
        defaultedProperties.append(
          DefaultedProperty(
            nameSource: nameSource,
            expressionSource: initializer
          )
        )

      case .recordName, .cloudField:
        guard let type = binding.typeAnnotation?.type else {
          issues.append(
            ModelIssue(
              node: Syntax(binding),
              diagnostic: .explicitTypeRequired(displayName)
            )
          )
          continue
        }
        guard let parsedType = parsePrimitiveType(type) else {
          let diagnostic: CloudDiagnostic =
            marker.kind == .recordName
            ? .invalidIdentityType
            : .unsupportedType(type.trimmed.description)
          issues.append(ModelIssue(node: Syntax(type), diagnostic: diagnostic))
          if marker.kind == .recordName {
            identityMarkerCount += 1
          }
          continue
        }

        let property = ParsedProperty(
          nameSource: nameSource,
          typeSource: type.trimmed.description,
          baseType: parsedType.base,
          isOptional: parsedType.isOptional
        )

        switch marker.kind {
        case .recordName:
          identityMarkerCount += 1
          if hasArguments(marker.attribute) {
            issues.append(
              ModelIssue(
                node: Syntax(marker.attribute),
                diagnostic: .invalidIdentityArguments
              )
            )
          } else if identityMarkerCount > 1 {
            issues.append(
              ModelIssue(node: Syntax(variable), diagnostic: .duplicateIdentity)
            )
          } else if property.isOptional
            || (property.baseType != .uuid && property.baseType != .string)
          {
            issues.append(
              ModelIssue(node: Syntax(type), diagnostic: .invalidIdentityType)
            )
          } else {
            identity = property
          }

        case .cloudField:
          guard property.baseType != .uuid else {
            issues.append(
              ModelIssue(
                node: Syntax(type),
                diagnostic: .unsupportedType(type.trimmed.description)
              )
            )
            continue
          }
          guard
            let fieldKey = parseFieldKey(
              from: marker.attribute,
              issues: &issues
            )
          else {
            continue
          }
          guard fieldKeys.insert(fieldKey.value).inserted else {
            issues.append(
              ModelIssue(
                node: Syntax(marker.attribute),
                diagnostic: .duplicateFieldKey(fieldKey.value)
              )
            )
            continue
          }
          fields.append(ParsedField(property: property, key: fieldKey))

        case .cloudLocal, .relationship, .transient:
          break
        }
      }
    }
  }

  if identityMarkerCount == 0 {
    issues.append(
      ModelIssue(node: Syntax(declaration), diagnostic: .missingIdentity)
    )
  }

  return ParsedModel(
    identity: identity,
    fields: fields,
    defaultedProperties: defaultedProperties,
    issues: issues
  )
}

private func classificationMarkers(
  of variable: VariableDeclSyntax
) -> [(kind: MarkerKind, attribute: AttributeSyntax)] {
  variable.attributes.compactMap { element in
    guard case .attribute(let attribute) = element else { return nil }
    let name = attribute.attributeName.trimmed.description
      .split(separator: ".")
      .last
      .map(String.init)

    switch name {
    case "CloudField":
      return (.cloudField, attribute)
    case "CloudRecordName":
      return (.recordName, attribute)
    case "CloudLocal":
      return (.cloudLocal, attribute)
    case "Relationship":
      return (.relationship, attribute)
    case "Transient":
      return (.transient, attribute)
    default:
      return nil
    }
  }
}

private func parseFieldKey(
  from attribute: AttributeSyntax,
  issues: inout [ModelIssue]
) -> ParsedStringLiteral? {
  guard
    let arguments = attribute.arguments?.as(LabeledExprListSyntax.self),
    arguments.count == 1,
    let argument = arguments.first,
    argument.label == nil
  else {
    issues.append(
      ModelIssue(node: Syntax(attribute), diagnostic: .invalidFieldArguments)
    )
    return nil
  }
  guard let literal = parseStringLiteral(argument.expression) else {
    issues.append(
      ModelIssue(
        node: Syntax(argument.expression),
        diagnostic: .fieldKeyLiteralRequired
      )
    )
    return nil
  }
  guard literal.value.isEmpty == false else {
    issues.append(
      ModelIssue(node: Syntax(argument.expression), diagnostic: .emptyFieldKey)
    )
    return nil
  }
  return literal
}

private func parseStringLiteral(_ expression: ExprSyntax) -> ParsedStringLiteral? {
  guard
    let literal = expression.as(StringLiteralExprSyntax.self),
    let value = literal.representedLiteralValue
  else {
    return nil
  }
  return ParsedStringLiteral(
    source: expression.trimmed.description,
    value: value
  )
}

private func hasArguments(_ attribute: AttributeSyntax) -> Bool {
  guard let arguments = attribute.arguments?.as(LabeledExprListSyntax.self) else {
    return false
  }
  return arguments.isEmpty == false
}

private func parsePrimitiveType(
  _ type: TypeSyntax
) -> (base: PrimitiveType, isOptional: Bool)? {
  if let optional = type.as(OptionalTypeSyntax.self) {
    guard let wrapped = parsePrimitiveType(optional.wrappedType), !wrapped.isOptional else {
      return nil
    }
    return (
      base: wrapped.base,
      isOptional: true
    )
  }

  let source = type.trimmed.description
  let primitive: PrimitiveType?
  switch source {
  case "String", "Swift.String":
    primitive = .string
  case "Bool", "Swift.Bool":
    primitive = .bool
  case "Int", "Swift.Int":
    primitive = .int
  case "Int64", "Swift.Int64":
    primitive = .int64
  case "Double", "Swift.Double":
    primitive = .double
  case "Date", "Foundation.Date":
    primitive = .date
  case "Data", "Foundation.Data":
    primitive = .data
  case "UUID", "Foundation.UUID":
    primitive = .uuid
  default:
    primitive = nil
  }
  guard let primitive else { return nil }
  return (base: primitive, isOptional: false)
}
