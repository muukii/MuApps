import CloudKit
import Foundation

/// Fetches private-database metadata using macOS iCloud authentication.
///
/// This diagnostic never starts the app or a sync engine. Change tokens remain
/// in memory, and empty desired keys prevent text or media fields from loading.
@main
struct CloudKitFetch {
  static func main() async {
    var report = Report(
      environment: Bundle.main.object(forInfoDictionaryKey: "CloudKitEnvironment") as? String ?? "unknown"
    )

    do {
      let arguments = try Arguments(Array(CommandLine.arguments.dropFirst()))
      let container = CKContainer(identifier: report.container)
      progress("Checking native iCloud account status...")
      let accountStatus = try await container.accountStatus()
      switch accountStatus {
      case .available: report.accountStatus = "available"
      case .noAccount: report.accountStatus = "noAccount"
      case .restricted: report.accountStatus = "restricted"
      case .couldNotDetermine: report.accountStatus = "couldNotDetermine"
      case .temporarilyUnavailable: report.accountStatus = "temporarilyUnavailable"
      @unknown default: report.accountStatus = "unknown"
      }
      guard accountStatus == .available else {
        throw DiagnosticError.accountUnavailable(report.accountStatus)
      }

      let database = container.privateCloudDatabase
      progress("Fetching private record zones...")
      let zones = try await database.allRecordZones()
      report.discoveredZoneCount = zones.count
      let selectedZones = zones.filter { arguments.zone == nil || $0.zoneID.zoneName == arguments.zone }
      if let zone = arguments.zone, selectedZones.isEmpty {
        throw DiagnosticError.zoneNotFound(zone)
      }

      for zone in selectedZones.sorted(by: { $0.zoneID.zoneName < $1.zoneID.zoneName }) {
        var result = ZoneReport(name: zone.zoneID.zoneName)
        guard zone.capabilities.contains(.fetchChanges) else {
          result.skippedReason = "Zone does not support fetching changes."
          report.zones.append(result)
          continue
        }

        do {
          var token: CKServerChangeToken?
          repeat {
            progress("Fetching metadata from \(zone.zoneID.zoneName), page \(result.pagesFetched + 1)...")
            let changes = try await database.recordZoneChanges(
              inZoneWith: zone.zoneID,
              since: token,
              desiredKeys: [],
              resultsLimit: arguments.limit
            )
            result.pagesFetched += 1
            result.moreComing = changes.moreComing
            result.deletionsReturned += changes.deletions.count
            for (recordID, modification) in changes.modificationResultsByID {
              do {
                let record = try modification.get().record
                result.records.append(
                  RecordMetadata(
                    name: record.recordID.recordName,
                    type: record.recordType,
                    createdAt: record.creationDate,
                    modifiedAt: record.modificationDate
                  )
                )
              } catch {
                result.errors.append(Failure(operation: "fetch record \(recordID.recordName)", error: error))
              }
            }
            token = changes.changeToken
          } while arguments.allPages && result.moreComing
        } catch {
          result.errors.append(Failure(operation: "fetch zone changes", error: error))
        }
        result.records.sort { ($0.type, $0.name) < ($1.type, $1.name) }
        report.zones.append(result)
      }
    } catch {
      report.errors.append(Failure(operation: "native CloudKit fetch", error: error))
    }

    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      let data = try encoder.encode(report)
      FileHandle.standardOutput.write(data)
      FileHandle.standardOutput.write(Data("\n".utf8))
    } catch {
      progress("Cannot encode diagnostic output: \(error)")
      exit(1)
    }
    exit(report.errors.isEmpty && report.zones.allSatisfy { $0.errors.isEmpty } ? 0 : 1)
  }

  private static func progress(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
  }
}

/// Bounds each metadata request and optionally selects one existing remote zone.
fileprivate struct Arguments {
  var zone: String?
  var limit = 20
  var allPages = false

  init(_ values: [String]) throws {
    var index = 0
    while index < values.count {
      switch values[index] {
      case "--all-pages":
        allPages = true
      case "--zone", "--limit":
        let option = values[index]
        index += 1
        guard index < values.count else { throw DiagnosticError.invalidArguments }
        if option == "--zone" {
          zone = values[index]
        } else {
          guard let value = Int(values[index]), (1...200).contains(value) else {
            throw DiagnosticError.invalidArguments
          }
          limit = value
        }
      default:
        throw DiagnosticError.invalidArguments
      }
      index += 1
    }
  }
}

/// Records one bounded server observation; it does not assert sync convergence.
fileprivate struct Report: Encodable {
  let timestamp = Date()
  let container = "iCloud.app.muukii.journal"
  let database = "private"
  let environment: String
  let fields = "system metadata only"
  var accountStatus = "notChecked"
  var discoveredZoneCount = 0
  var zones: [ZoneReport] = []
  var errors: [Failure] = []
}

/// Preserves page completeness and individual fetch failures for one zone.
fileprivate struct ZoneReport: Encodable {
  let name: String
  var pagesFetched = 0
  var moreComing = false
  var deletionsReturned = 0
  var skippedReason: String?
  var records: [RecordMetadata] = []
  var errors: [Failure] = []
}

/// Contains only server-owned record metadata, with no user-authored fields.
fileprivate struct RecordMetadata: Encodable {
  let name: String
  let type: String
  let createdAt: Date?
  let modifiedAt: Date?
}

/// Retains the error code needed to distinguish authentication and server failures.
fileprivate struct Failure: Encodable {
  let operation: String
  let domain: String
  let code: Int
  let message: String

  init(operation: String, error: any Error) {
    let error = error as NSError
    self.operation = operation
    domain = error.domain
    code = error.code
    message = error.localizedDescription
  }
}

/// Reports command input and account conditions before a record request can run.
fileprivate enum DiagnosticError: Error {
  case invalidArguments
  case accountUnavailable(String)
  case zoneNotFound(String)
}
