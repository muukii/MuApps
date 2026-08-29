# CloudKitData

`CloudKitData` is an experimental Swift package for declaring an explicit
CloudKit wire schema on an application-owned SwiftData model.

The package does not own concrete application models. Types such as `Card` and
`Vault` remain in the consuming application's first-party module. The package
provides macros, immutable descriptors, transport-neutral primitive values,
and type-erased schema registration.

```swift
import CloudKitData
import Foundation
import SwiftData

@Model
@CloudSynced(recordType: "Card")
public final class Card {
  @Attribute(.unique)
  @CloudRecordName
  public var id: UUID

  @CloudField("body")
  public var body: String

  public init(id: UUID = UUID(), body: String) {
    self.id = id
    self.body = body
  }
}

let schema = try CloudDataSchema(models: [Card.self])
```

Every synchronized field has an explicit literal key. Custom stored codecs are
intentionally unsupported: domain-specific values should be computed from raw
primitive properties.

## Integrated stack

`CloudKitDataStack` is a separate product. It imports CloudKit internally, but
its public setup, routing, errors, and observation use library-owned values.

```swift
import CloudKitData
import CloudKitDataStack

let storeConfiguration = Cl    oudDataStoreConfiguration(
  id: .init(rawValue: "primary"),
  location: .file(applicationSupportURL.appendingPathComponent("Content.store")),
  remoteZone: .init(
    databaseScope: .private,
    zoneID: .init(zoneName: "primary-zone")
  )
)

let stack = try CloudKitDataStack(
  schema: schema,
  stores: CloudDataStoreDirectory(
    knownStores: [storeConfiguration],
    engineStateDirectoryURL: applicationSupportURL.appendingPathComponent("SyncState")
  ),
  transport: .cloudKit(
    containerIdentifier: "iCloud.example.app",
    databaseScopes: [.private]
  )
)

await stack.start()
```

Previews and networkless tests use the same setup with `transport: .offline`.
Local stores open during initialization; CloudKit availability is represented
separately by `stack.observation`.

### Account changes

CloudKit clears an engine's account-scoped state when the signed-in account
changes. The stack therefore persists a fail-closed
`.accountChangeRequiresResolution` state, stops every engine, and keeps local
stores/outbox writes available. After the product has decided that retained
local data may be synchronized to the current account, explicitly restart clean
engines:

```swift
if case .accountChangeRequiresResolution =
  stack.observation.transportAvailability
{
  // Apply the product's keep/delete/migration policy first.
  try await stack.resumeTransportAfterAccountChange()
}
```

Do not call this automatically for an account switch. If local account-scoped
stores are replaced or deleted, construct a new stack after that policy work.

### Authored transactions

The stack does not intercept arbitrary `ModelContext.save()` calls. Every
synchronized authored write explicitly records its intent inside the same
SwiftData save:

```swift
let store = stack.store(for: .init(rawValue: "primary"))!

try store.transaction { transaction in
  card.body = "Updated"
  try transaction.synchronize(card)
}
```

Use `transaction.insert(model)` and `transaction.delete(model)` for the common
create/delete cases. The durable outbox stores only record identity and intent;
the current model is encoded immediately before a CKSyncEngine batch.

## Target boundaries

- Concrete SwiftData models stay in the consumer module.
- `CloudKitData` does not import CloudKit or expose `CKRecord` types.
- `CloudKitDataStack` owns stable ModelContainers, library system entities,
  transactional outbox, primitive CKRecord conversion, private/shared
  CKSyncEngine lifecycle/state, account-change gating, custom-zone routing,
  and observable activity.
- `CloudKitDataStack` exposes no CloudKit SDK type in its public declarations.
- Assets, relationships, shares, cross-process locking, and domain-specific
  conflict/deletion behavior remain consumer adapter responsibilities.
- The initial generic scalar importer uses record-level local-pending-wins and
  a main-actor authored writer; these are reviewed again at app integration.

## Requirements

- Xcode 26.6 / Apple Swift 6.3.x
- iOS 17 or later
- macOS 14 or later

## License

This package currently follows the repository's Personal Use License. A
package-specific publication license has not yet been selected.
