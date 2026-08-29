import Foundation

/// A fixed primitive category supported by the generated wire schema.
///
/// The closed enum intentionally prevents applications from adding custom
/// stored codecs through protocol conformances.
public enum CloudPrimitiveKind: String, CaseIterable, Sendable, Hashable {
  /// A Swift `String` value.
  case string

  /// A Swift `Bool` value.
  case bool

  /// A platform-width Swift `Int` value.
  case int

  /// A fixed-width Swift `Int64` value.
  case int64

  /// A Swift `Double` value.
  case double

  /// A Foundation `Date` value.
  case date

  /// A Foundation `Data` value.
  case data
}

/// A transport-neutral primitive value produced from an application model.
///
/// CloudKit adapters translate this closed representation at the transport
/// boundary. An absent dictionary entry represents an absent optional field.
public enum CloudPrimitiveValue: Sendable, Hashable {
  /// A synchronized String payload.
  case string(String)

  /// A synchronized Boolean payload.
  case bool(Bool)

  /// A synchronized platform-width integer payload.
  case int(Int)

  /// A synchronized fixed-width integer payload.
  case int64(Int64)

  /// A synchronized double-precision floating-point payload.
  case double(Double)

  /// A synchronized timestamp payload.
  case date(Date)

  /// A synchronized inline binary payload.
  case data(Data)

  /// The schema category corresponding to this value.
  public var kind: CloudPrimitiveKind {
    switch self {
    case .string:
      .string
    case .bool:
      .bool
    case .int:
      .int
    case .int64:
      .int64
    case .double:
      .double
    case .date:
      .date
    case .data:
      .data
    }
  }
}
