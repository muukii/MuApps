# SwiftData + CloudKit Data Stack 設計仕様

- Status: Draft — Phase 2 package runtime foundation implemented
- Last updated: 2026-08-29
- Scope: reusable persistence / sync foundation
- Initial consumer: Tinycurve `JournalVault`

この文書は、SwiftDataをlocal persistence、CloudKitをremote transportとして使う
アプリ向けの再利用可能なdata stackを定義する。

Tinycurve固有の現在／目標architectureは
[`Apps/Journal/docs/VAULT_SYNC_DESIGN.md`](../Apps/Journal/docs/VAULT_SYNC_DESIGN.md)
がsource of truthである。この文書は、その中から他アプリでも同じ意味を持つ
model mapping、schema、transactional outbox、CKSyncEngine lifecycle、observationを
独立libraryへ抽出するためのcontractを扱う。

ここにあるAPI名とコード例はtarget APIである。`CloudKitData`のschema/macro foundationと
`CloudKitDataStack`のpackage-only runtime foundationは実装済みで、Tinycurveへの接続はまだ行わない。

## Tracking

- [Notion SPEC-23: SwiftData + CloudKit Data Stack](https://app.notion.com/p/3ca18017d4c181e39e8ad921813d4d56)
- [Notion TASK-89: Specify integrated SwiftData + CloudKit data stack](https://app.notion.com/p/3ca18017d4c181c99dececb7a572f490)
- [Notion TASK-95: Implement CloudKitDataStack package runtime](https://app.notion.com/p/3cb18017d4c1812eb9eff88131c467b0)
- [ADR-24: Use SwiftData models as the canonical source for explicit CloudKit sync](https://app.notion.com/p/3ca18017d4c18154b85fc2caf06ff567)
- [ADR-25: Unify SwiftData and CloudKit setup while keeping readiness independent](https://app.notion.com/p/3ca18017d4c18102aa77e607453a041b)

## 決定の要約

1. SwiftData `@Model`をlocal／CloudKit両方の唯一のauthoring sourceにする。
2. `@CloudSynced(recordType:)`がCloudKit descriptor、primitive field mapping、merge、
   materializeを生成し、各user fieldは`@CloudField("stableKey")`でkeyを必ず明示する。
   Custom codec extension pointは設けない。
3. 現在のwrapper型`@CloudKitRecord`とaccessor型`@CKField`は移行完了時に削除する。
4. `CloudDataSchema`がSwiftData schemaとCloudKit record registryを同じmodel listから作る。
5. `CloudKitDataStack`がstore、transactional outbox、private/shared `CKSyncEngine`、
   engine state、import routing、observationを1つのcomposition rootとして所有する。
6. setupは1つにするが、local store readinessとCloudKit availabilityは分離する。
   offline、signed-out、network failureでもlocal read/writeとoutbox作成を継続する。
7. Synced stored propertyはSwiftDataとCloudKitの共通primitive valueへ限定する。
   Enum、typed identifier、`Coordinate`などのdomain typeはraw propertyから作るcomputed
   propertyとして表現する。
8. relationship repair、asset file lifecycle、share、domain conflict／deletion policyは
   汎用libraryへ押し込まず、consumer adapterに残す。

## 背景と問題

現在のTinycurveでは、1つの同期modelを追加または変更すると、概ね次の4箇所を
一致させる必要がある。

| 定義 | 現在の例 | 問題 |
| --- | --- | --- |
| SwiftData model | `Content/Card.swift` | local truth |
| CKRecord wrapper | `Sync/CardRecord.swift` | 同じfieldを再宣言する |
| mapper | `Sync/VaultRecordMapper.swift` | encodeとmergeを再記述する |
| schema manifest | `Sync/VaultCloudKitSchema.swift` | key、型、required policyを再記述する |

さらに、`VaultContentStore.schema`と`JournalVaultRuntime`にもmodel listとdata stackの
組み立てがある。型の追加自体より「すべての手書き定義を同時に変えたか」の確認が
難しく、CloudKit wire schemaのdriftをcompilerが止められない。

現在の`@CKField`は、`CKRecord`を所有するwrapperのstored propertyをcomputed propertyへ
変換するaccessor macroである。同じmacroをSwiftData `@Model`へ付けると、SwiftDataが
生成するpersistence accessorsとCloudKit accessorsが同じpropertyを所有することになる。
したがって、既存macroを`@Model`へ移植する形は採用しない。

## Goals

- modelのfield、Swift type、CloudKit keyを原則1箇所で宣言する。
- simple model追加時の作業を、明示的なfield contractを持つ`@Model`定義と
  `CloudDataSchema`へのtype追加だけにする。
- CloudKit record type／field keyを明示的でreview可能なwire contractとして維持する。
- local mutationとdurable outbox mutationを同じSwiftData transactionでcommitする。
- `CKSyncEngine`の自動scheduleとreliabilityを使いつつ、appが必要な状態と診断を外側で持つ。
- private/shared database、複数zone、複数local store、offline preview/testを同じsetup APIで扱う。
- Tinycurve以外のappがJournal domain typeへ依存せず利用できるpackage boundaryにする。
- schema evolution、engine-state invalidation、unknown record handlingを明示する。
- Custom typeのtransport変換をlibrary extension pointにせず、永続化／wire shapeをraw valueとして
  model source上に見える形にする。

## Non-goals

- SwiftData managed CloudKit mirroringを再び有効にすること。
- `CKSyncEngine`を低レベル`CKDatabase` pollingで置き換えること。
- runtime `Mirror`でmodelを暗黙にserializeすること。
- App-defined typeをcustom codec、`Codable`、`ValueTransformer`でCloudKit fieldへ変換すること。
- `Data`を任意のmodel serialization用escape hatchとして推奨すること。
- 任意の`ModelContext.save()`を後から監視し、transactional outboxを保証すること。
- CloudKit ConsoleのDevelopment schema作成やProduction deployを自動化すること。
- relationship、tree topology、share permission、logical deletionを全app共通のpolicyにすること。
- 「CloudKit全体と完全一致した」「他deviceまで反映済み」というglobal convergenceを表示すること。
- 初期versionでpublic databaseを扱うこと。対象はprivate/shared databaseとcustom zoneである。

## Architecture

```mermaid
flowchart LR
  App["App / domain layer"]
  Schema["CloudDataSchema<br/>SwiftData models + generated descriptors"]
  Stack["CloudKitDataStack"]
  Registry["Local store registry<br/>ModelContainer per store"]
  Outbox["Durable outbox + sync metadata"]
  Engine["CKSyncEngine<br/>private / shared"]
  CloudKit["CloudKit custom zones"]
  Observation["CloudDataSyncObservation"]
  Hooks["Consumer hooks<br/>asset / relationship / policy"]

  App --> Schema
  App --> Stack
  Schema --> Stack
  Stack --> Registry
  Registry --> Outbox
  Stack --> Engine
  Engine <--> CloudKit
  Stack --> Observation
  Stack --> Hooks
  Hooks --> Registry
```

`CKSyncEngine`はtransport coordinatorである。local truth、pending work、merge policy、
user-visible statusのsource of truthにはしない。

## Package boundary

初期のpackage構成は次を目標とする。

```text
Packages/CloudKitData/
  Package.swift
  Sources/
    CloudKitData/
      Schema/
      Primitive/
    CloudKitDataStack/
      Store/
      Transport/
      Observation/
    CloudKitDataMacros/
  Tests/
    CloudKitDataMacrosTests/
    CloudKitDataTests/
    CloudKitDataStackTests/
```

| Product / target | Responsibility |
| --- | --- |
| `CloudKitData` | CK-freeなmacro declaration、primitive value、descriptor、schema registration |
| `CloudKitDataMacros` | `@CloudSynced`とproperty marker macroのsource generation／diagnostics |
| `CloudKitDataStack` | SwiftData store、system model、outbox、CKRecord変換、CKSyncEngine、observation。CloudKit importはtarget内部だけ |
| `JournalVault` | SwiftData domain model、store contract、model annotation、domain transaction |
| `JournalVaultCloudKit` | container／zone routing、asset、relationship、share、conflict／deletion policyを接続するadapter |
| app shell | stack composition、lifecycle、UIへのobservation projection |

Phase 1の`CloudKitData`と`CloudKitDataMacros`は具体的なSwiftData `@Model`を一切定義せず、
`CloudKit`もimportしない。`Card`、`Vault`、`Activity`などのmodel sourceはapp-ownedな
first-party moduleである`JournalVault`に残る。Packageが提供するのは、そのconsumer modelへ付ける
macroと、生成mappingを登録するlibrary-owned contractだけである。

`CloudKitDataStack`と後続の`JournalVaultCloudKit`は`CloudKit`をimportしてよい。一方、
`CloudKitData`のpublic/generated APIと`JournalVault`のpublic APIは`CKRecord`、
`CKRecordZone.ID`、`CKError`などCloudKit SDK型を公開しない。record value、zone identity、
transport failureはlibrary-ownedな値／protocolへ変換し、Tinycurveのfeature/UI層は原則として
`CloudKit`をimportしない。このimport firewallをmodule testとrepository scanで固定する。

Phase 1ではpackageをTuist workspaceやTinycurve targetのdependencyへ追加しない。Standalone
SwiftPM packageとしてmacro expansion、SwiftData runtime、macOS／generic iOS Simulator buildを
先に成立させ、app integrationは別taskで行う。

現在の`Apps/Journal/Packages/CloudKitSupport`から再利用できるdescriptor、required／optional
validation、record metadata preservationの考え方は`CloudKitData`へ移す。ただし任意型を受ける
field codec、wrapper ownershipを前提とする`CloudKitRecordTransport`、`@CloudKitRecord`、
`@CKField`はpublic APIとして残さない。

## Canonical model authoring

### Target syntax

```swift
import CloudKitData
import SwiftData

@Model
@CloudSynced(recordType: "Card")
public final class Card {
  @Attribute(.unique)
  @CloudRecordName
  public var id: UUID

  @CloudField("kind")
  public var kindRawValue: String

  @CloudField("body")
  public var body: String

  @CloudField("completedAt")
  public var completedAt: Date?

  @CloudField("createdAt")
  public var createdAt: Date

  @CloudField("updatedAt")
  public var updatedAt: Date

  @CloudField("locationLatitude")
  public var locationLatitude: Double?

  @CloudField("locationLongitude")
  public var locationLongitude: Double?

  @Relationship(deleteRule: .cascade, inverse: \Attachment.card)
  public var attachments: [Attachment] = []

  public var kind: Kind {
    get { Kind(rawValue: kindRawValue) ?? .unknown }
    set { kindRawValue = newValue.rawValue }
  }

  public var location: Coordinate? {
    get {
      guard let locationLatitude, let locationLongitude else { return nil }
      return Coordinate(latitude: locationLatitude, longitude: locationLongitude)
    }
    set {
      locationLatitude = newValue?.latitude
      locationLongitude = newValue?.longitude
    }
  }
}
```

このclassがlocal domain modelであり、別の`CardRecord` classは書かない。
このclass自体も`CloudKitData` packageではなく`JournalVault`に置く。生成されるprivate helperは
implementation detailであり、app UIやdomain APIへ`CKRecord`を公開しない。Domain codeは
`kind`や`location`を使い、raw propertyはSwiftDataと
CloudKitのschema boundaryとして扱う。Invariantを守る必要があるraw propertyは、macro compositionが
許す範囲でsetterを狭め、domain mutationをcomputed propertyまたは明示methodへ集約する。

### Field inclusion rules

`@CloudSynced` modelのSwiftData persisted propertyは、source上で次のどれか1つに必ず
分類する。

- `@CloudField("stableServerKey")`を付けたCloudKit user field。
- `@CloudRecordName`を付けたrecord identity。
- `@CloudLocal`を付けたlocal-only persisted field。
- SwiftData `@Relationship`または`@Transient`として既に分類されたproperty。

Unannotated persisted scalar propertyは暗黙に同期もlocal-onlyにもせず、macro diagnosticで
compileを止める。`static`とcomputed propertyはschema classificationの対象外とし、
`@CloudField`をcomputed propertyへ付けることも禁止する。同期shapeは必ずstored raw propertyとして
source上に現れなければならない。

CloudKit field keyはSwift property名から一切推測しない。すべてのfieldで必ず
`@CloudField`の第1引数へstable keyを書く。Swift propertyをrenameしてもannotationのkeyを
変えない限りwire schemaは変わらない。

### Marker macros

| Marker | Meaning |
| --- | --- |
| `@CloudRecordName` | stable `CKRecord.ID.recordName`を作るidentity property |
| `@CloudField("...")` | required stable field key。Property typeはlibrary-defined primitive whitelistに限る |
| `@CloudLocal` | SwiftDataにはpersistするがCloudKitへ送らないproperty |
| `@CloudField("...", index: .queryable)` / `index: .sortable` | deployed schemaへ期待するindexをmanifestに記録するrare override |

これらのproperty markerはstored propertyをcomputed propertyへ変えず、storageやaccessorを
生成しない。`@CloudSynced`がoriginal source syntaxから読むmetadataとしてだけ働く。
全synced fieldへmarkerを書く点は明示的だが、現在の`@CKField`とはownershipが異なる。
新しい`@CloudField`は同じSwiftData model上のwire contractであり、`CKRecord` wrapperや
getter/setterを生成しない。`@CloudField`にcodec引数はなく、`CloudFieldCodec`のような
consumer conformance pointも設けない。Library内部にはprimitiveごとの固定bridgeを持てるが、
app-defined typeの変換には使えない。

### Stable identity

- `recordType`はSwift type名から推測せず、`@CloudSynced(recordType:)`のliteralをwire nameとする。
- record nameは1modelにつきちょうど1つ必要である。
- Property名が`id`でも`@CloudRecordName`を省略しない。record identityもsource上で明示する。
- identity propertyは通常のCloudKit user fieldへ重複保存しない。
- built-in identityは`UUID`と`String`から開始する。`UUID`からrecord-name stringへの変換は
  `@CloudRecordName`だけが持つ固定規則であり、custom codecではない。
- `Card.TypedID`のようなdomain identifierはstored `UUID`／`String`から作るcomputed propertyにする。

### Generated contract

`@CloudSynced`は概念上、modelごとに次を生成する。

- stable record typeとfield descriptorを持つ`CloudModelDescriptor`。
- app modelとlibrary-owned `CloudRecordSnapshot`の間を変換するprivate encode／decode helper。
- snapshotをvalidationし、existing modelへmergeするprivate helper。
- snapshotからnew SwiftData modelをmaterializeするprivate initializer。
- 公開生成memberを`cloudModelRegistration`だけに絞った`CloudSyncedModel` conformanceと
  type-erased schema registration entry。
- macro expansion testsでreviewできるdeterministic manifest。

Modelごとのpublic `CloudSnapshot` typeや`CKRecord` adapterは生成しない。
`CloudRecordSnapshot`はrecord nameとprimitive field dictionaryだけを持つlibrary共通のimmutable
valueであり、app modelの代替ではない。`CloudKitDataStack`がこのsnapshotと`CKRecord`を
相互変換し、system fieldsやzone identityなどのCloudKit metadataをtransport側で扱う。

生成コードはSwiftData `@Model`が生成したbacking memberを参照しない。attached macroの各roleは
独立してoriginal declarationを見るため、`@CloudSynced`はsourceに書かれたpropertyだけを解析し、
通常のproperty accessを通してencode／mergeする。

Member roleとextension roleは状態を共有できないため、それぞれ同じoriginal declarationを
deterministically再解析する。Production implementationでは解析規則を1つのpure parserへ集約し、
両roleから呼び出す。Member生成がsource diagnosticで失敗したmodelへextension conformanceだけを
生成して二次errorを増やさないよう、extension roleも同じstructural validationを行う。

Swift macroは`import`を生成できない。model fileは`SwiftData`と`CloudKitData`を明示importし、
生成surfaceは`CloudKitData`の型だけを参照する。domain modelが直接`CloudKit`をimportせず、
macro expansionにもCloudKit SDK型が現れないことをcompile-time contractとする。

### Phase 0 feasibility result

2026-08-28にXcode 26.6（17F113）／Apple Swift 6.3.3のisolated Swift packageで、
実際のSwiftDataとCloudKitをimportしたcompile／runtime spikeを行った。これはmacro expansion文字列の
比較だけではなく、generated APIを実行した結果である。

| Check | Result |
| --- | --- |
| `@Model`と`@CloudSynced`の同一public classへの付与 | Pass |
| `@Model`／`@CloudSynced`のannotation順序を逆転 | Pass |
| no-op peer markerと`@Attribute`／`@Relationship`／`@Transient`の併用 | Pass |
| UUID／String record identity、全primitive／optional descriptor generation | Pass |
| generated `CKRecord` encode、decode、existing-model merge | Pass |
| generated initializerによるnew model materialization | Pass |
| in-memory `ModelContainer`へのinsert、save、fetch | Pass |
| generic iOS Simulator向けarm64／x86_64 build | Pass |
| custom stored type、UUID user field、unclassified field、computed field、default不足のfocused diagnostic | Pass |

`swift test`は4 testsを実行して全件成功し、iOS Simulator SDK buildも成功した。したがって、
この設計の中心である「1つのSwiftData model sourceからCloudKit mappingとmaterializationを生成する」
ことに、現在のsupported toolchain上のcompiler blockerはない。ただしspikeはproduction packageではなく、
macro APIのsource compatibility、schema migration、Tinycurve mapper parityは後続phaseのgateとして残る。

### Materialization

new remote recordからclass instanceを作る処理はmacro実装上の最大riskだったが、Phase 0で
次のsupported shapeについて成立を確認した。

初期contractは次のとおり。

1. Macroがprimitive field snapshotとhidden materialization initializerを生成する。
2. synced fieldはsnapshot値を使う。
3. relationship、transient、local-only fieldにはsource上の明示defaultを必須とし、その式を使う。
4. required remote fieldが欠ける場合はstructured validation errorとしてrecordをrejectする。
5. source defaultを持てないlocal-only／relationship invariant向けのfactory hookはPhase 1に含めず、
   実際のapp modelをvertical sliceへ移す前に別途reviewする。

Generated initializerが`@Model`とcomposeし、relationship、transient、local-only defaultを
初期化したinstanceをSwiftDataへ保存／再取得できることはPhase 0で確認済みである。Defaultを
sourceから決定できないmodelに対してmacroがdomain invariantを推測することはできないため、
generated snapshotと最小factory hookをfallback boundaryにする。これは第2のCloudKit modelを
要求するものではない。

明示default必須はcompiler capabilityの限界ではなく、remote materialization時のlocal stateを
source上でreview可能にするための初期API contractである。Optionalの暗黙`nil`などを将来許す場合も、
macroによる暗黙推測ではなくversionedな規則として追加する。

### Primitive field support

`@CloudField`が初期versionで受理するstored propertyは、SwiftDataがprimitiveとしてpersistでき、
CloudKit fieldへcustom serializationなしでbridgeできる次のscalarに限定する。

- `String`
- `Bool`
- `Int`／`Int64`。CloudKit schema kindはsigned 64-bit integerへ正規化する
- `Double`
- `Date`
- `Data`
- 上記のoptional variant

このwhitelistはlibraryのpublic contractである。`UUID`、`URL`、enum、app-defined `Codable`、
typed identifier、`Coordinate`、collectionを`@CloudField`へ付けるとmacro errorにする。たとえば
UUID user fieldはstable stringをstored propertyにし、domain UUIDはcomputed propertyで提供する。
`Data`は実際のbytes payloadには使えるが、unsupported modelを丸ごとencodeしてwhitelistを
迂回するためのtransport codecにはしない。

Attached macroが読めるのはtype-check後のsemantic typeではなくsource syntaxである。初期versionは
上記primitiveのcanonical spellingを明示的に受理し、typealiasや同名のapp-defined typeを
primitiveとして推測しない。生成されるfixed bridgeにもconcrete primitive型を要求させ、parserと
compilerの二段でunsupported typeを止める。このsyntactic whitelistはAPI上の意図的な制約であり、
custom codecを戻す理由にはしない。

CloudKit自体が受理する`CLLocation`、`CKRecord.Reference`、`CKAsset`も、SwiftDataとの共通
primitive scalarではないため通常の`@CloudField`対象外とする。Locationはlatitude／longitudeの
`Double`へ分解し、referenceはstable raw identifierとしてmodel化する。Assetはupload temporary
file、download destination、cleanup、retry時のfile availabilityをstore contextと一緒に扱う
consumer hookへ分離する。

現行Tinycurveの`Card.location: Coordinate?`とCloudKitの`location: CLLocation`はこのcontractに
適合しない。Target modelはadditiveなprimitive fieldsへ移し、既存`location` recordを読む必要が
ある期間だけJournal側にmigration readerを置く。これはgeneric codec APIとしてpackageへ公開せず、
migration完了後に削除する。Production schema上の旧fieldは破壊的に削除しない。

## Unified schema

### Target setup

```swift
let schema = try CloudDataSchema(
  replayGeneration: 1,
  models: [
    VaultInfo.self,
    Card.self,
    CardEdge.self,
    Attachment.self,
    AttachmentResource.self,
    VaultActivity.self,
    VaultNotificationPulse.self,
    PendingSharedWithYouNotice.self,
  ]
)
```

1つのmodel listから次を作る。

- SwiftData `Schema`。
- `CloudSyncedModel`だけを含むCloudKit adapter registry。
- sorted record type／field manifest。
- wire schema fingerprint。
- library-owned sync metadataとdurable outbox modelを含むinternal schema。

`@Model`だけで`@CloudSynced`ではないtypeはlocal schemaへ入るが、CloudKit registryには
入らない。上の例では`PendingSharedWithYouNotice`が該当する。

### Validation

`CloudDataSchema` constructionは少なくとも次をfail fastする。

- duplicated record type。
- 1record内のduplicated field key。
- record nameがない／複数あるmodel。
- persisted scalar propertyが`@CloudField`、`@CloudRecordName`、`@CloudLocal`の
  いずれにも分類されていないmodel。
- primitive whitelist外のtypeを持つsynced property。
- relationshipやtransient propertyへの矛盾したCloud marker。
- reserved CloudKit key／record typeの使用。
- model listにないtypeを参照するgenerated relationship descriptor。
- system modelとのSwiftData entity-name collision。

### Compatibility values

schemaは2つの異なるcompatibility valueを持つ。

| Value | Generated? | Purpose |
| --- | --- | --- |
| wire schema fingerprint | Yes | record type、field key、kind、index expectationのdrift検出 |
| replay generation | No | materialization、collision、unknown-record policy変更時のfull refetch判断 |

field shapeが同じでもimport behavior変更でreplayが必要なことがあるため、generationをfingerprintへ
統合しない。どちらの不一致もlocal contentやdurable outboxを削除せず、`CKSyncEngine`の
change-token stateだけをinvalidateする。

## Unified stack setup

### Target API

```swift
let dataStack = try CloudKitDataStack(
  schema: schema,
  stores: vaultStoreDirectory,
  transport: .cloudKit(
    containerIdentifier: "iCloud.app.muukii.journal",
    databaseScopes: [.private, .shared]
  )
)

await dataStack.start()
```

preview、macro tests、networkless integration testsは同じstackを次のように作る。

```swift
let dataStack = try CloudKitDataStack(
  schema: schema,
  stores: temporaryStoreDirectory,
  transport: .offline
)
```

`LoggingVaultSyncEngine`のために別のruntime graphを手で組み立てるのではなく、transport modeだけを
差し替える。

### Stack ownership

`CloudKitDataStack`は次を所有する。

- store IDごとにstableな`ModelContainer`を返すregistry。
- library system modelを含むSwiftData configuration。
- sync-safe transaction entry point。
- durable pending mutation staging／acknowledgement。
- private/shared databaseごとの`CKSyncEngine`とdelegate。
- versioned engine state persistence。
- record adapter registryとremote import routing。
- local mutation wakeup、activation、foreground fetch/send command。
- `CloudDataSyncObservation`。

Tinycurveでは複数vaultがそれぞれlocal SQLite storeとcustom zoneを持つ一方、
`CKSyncEngine`はdatabase scopeごとに共有する。このためstackは「1 ModelContainer = 1 engine」と
仮定しない。

### Store directory boundary

consumerはstore discoveryとdomain materializationを、具体的なclosure-backed valueとして渡す。
初期APIでは、実装が1つしかない段階でprotocol hierarchyを増やさない。

概念的には次を提供する。

- known local storesと各storeのstable ID。
- store URL、media/state directoryなどのlocal location。
- `CKDatabase.Scope`と`CKRecordZone.ID`へのrouting。
- storeを開く／process内のstable containerを返すoperation。
- unknown remote zoneをdomain catalogへmaterializeするoperation。
- remote zone deletion/revocationをdomainへ通知するoperation。

Tinycurveでは`VaultCatalogStore`と`VaultStoreRegistry`を包む
`VaultCloudDataStoreDirectory`がこのboundaryを実装する。catalog自体は汎用stackへ移さない。

## Readiness and lifecycle

setupを統合しても、availabilityを1つの`ready` Boolへ潰さない。

```text
Local store state
  opening -> ready | failed

Cloud transport state
  offline | starting | available | degraded(error) | accountUnavailable
  | accountChangeRequiresResolution(change)
```

- local store open failureは対象storeのread/writeを止めるfatal local errorである。
- CloudKit account、network、subscription、schema availability errorはlocal operationを止めない。
- local writeはoutboxへ残り、transport回復時にreseedする。
- `start()`はCloudKit successを待ってapp startupをblockしない。
- explicit `fetchChanges`／`sendChanges`は結果を返すが、自動scheduleの次回時刻は約束しない。
- `.offline`は意図的なtransport disabledであり、errorとして表示しない。
- iCloud account transitionはlocal dataのownership policyが解決するまでengineを停止し、
  process restartをまたいで`accountChangeRequiresResolution`を維持する。保持したlocal dataを
  current accountへ送ってよいとconsumerが判断した場合だけ
  `resumeTransportAfterAccountChange()`でclean engineを再生成する。

## Transactional write boundary

### Required invariant

local synced mutationと対応するpending mutationは、同じSwiftData context／transactionで
saveされなければならない。

```mermaid
flowchart LR
  Action["Domain action"]
  Transaction["Cloud data transaction"]
  Model["SwiftData model mutation"]
  Pending["PendingMutation upsert"]
  Commit["One local commit"]
  Wake["Sync wakeup"]

  Action --> Transaction
  Transaction --> Model
  Transaction --> Pending
  Model --> Commit
  Pending --> Commit
  Commit --> Wake
```

汎用stackは任意の`ModelContext` writeをinterceptしない。sync対象のdomain writeはstackが返す
transaction／writerを通し、変更したmodelのsave/delete intentを明示する。

Tinycurveの`VaultContentStore`はuser-facing write APIを維持し、その内部transactionを
stack writerへ載せ替える。SwiftUI viewからsynced modelへ直接writeして`modelContext.save()`する
経路はcontract violationとする。

### Local save

1. Domain transactionがmodelをinsert/update/deleteする。
2. Generated adapterがrecord identityとrecord typeを得る。
3. Same transactionでpending save/deleteをupsertする。
4. Commit後にsync actorをwakeする。
5. Processが直後に終了しても、次回startがdurable outboxからengine pending setをreseedする。

### Remote import

1. `CKSyncEngine` eventをdatabase scopeとzoneからstoreへrouteする。
2. Adapterがrecord shapeをvalidateする。
3. Existing modelをrecord nameでfetchし、generated mergeまたはmaterializationを行う。
4. Domain hookがrelationship repair、normalization、asset placementを行う。
5. Sync-owned transactionとしてsaveし、outboxを作らない。
6. Server system fieldsをsync metadataへ保存する。

### Acknowledgement

Server save/delete acknowledgementは、matching pending mutationとmetadataを同じstore
transactionで更新する。新しいlocal revisionが既にenqueueされている場合、古いackで新しいworkを
消さない。

## Outbox and sync metadata

library-owned system modelsはdomain modelと別entityとして保持する。

### Pending mutation

最低限、次のidentity／stateを持つ。

- record type、record name、operation(save/delete)。
- local revisionまたはgeneration。
- queued/staged state。
- created/updated timeとretry diagnostics。

Payload全体をoutboxへ複製せず、send時にcurrent SwiftData modelからgenerated adapterでrecordを
再構築する。これによりmodelとoutbox payloadの二重truthを避ける。deleteだけはmodelが消えた後も
送れるidentityを保持する。

### Sync metadata

最低限、次を持つ。

- record type、record name、zone identity。
- encoded CloudKit system fields／change tag。
- last accepted server revisionに必要な情報。

unknown user fieldを消さないため、outgoing updateはserver identity／change tagを持つrecord shellから
known fieldだけを変更する。field-preservation behaviorはCloudKit parity testで固定する。

## CKSyncEngine ownership

- Initial versionはprivate/shared databaseごとに1つの`CKSyncEngine`を持つ。
- 1engineが複数store／zoneを扱い、zone IDからstore directoryへrouteする。
- Engine stateはdatabase scopeごとのversioned envelopeとしてpersistする。
- Envelopeはformat version、container identifier、wire fingerprint、replay generation、
  nested CKSyncEngine serializationを持つ。
- Incompatible、legacy、decode failure stateは空のcurrent envelopeへ置換してからfull refetchする。
- Engine replacement時は古いdelegate callbackをgeneration tokenで無視する。
- Account changeは全engineをidentity guardから外し、engine stateをinvalidateして、
  transport-neutralなaccount change markerをdurableに保存する。Local content retentionはconsumer
  product policyへ委ね、明示resumeまでoutboxを別accountへreseedしない。

`pendingRecordZoneChanges == 0`は「engineが現在知っているpending changeがない」ことだけを意味する。
remote server、他device、subscription deliveryまで含む完全一致の根拠には使わない。

## Generated mapping and consumer hooks

### Generated by default

- primitive scalar field read/write。
- optional field clear。
- stable key mapping。
- record identity mapping。
- required shape validation。
- existing model merge。
- simple model materialization。
- descriptor／manifest。

### Consumer-owned hooks

次はdomain semanticsまたはfilesystem contextを必要とするため、明示hookとして残す。

- `CKAsset` upload URL creation、download move、temporary file cleanup。
- relationship referenceのout-of-order importとbatch後repair。
- placeholder rowを作るかrecordをrejectするかの判断。
- immutable Activityのようなappend-only materialization。
- field-wise／record-wise conflict policy。
- logical delete、subtree delete、physical cleanup。
- unknown zoneのcatalog materialization。
- zone-wide share、participant、subscription、notification policy。

Hookはgenerated scalar mappingを丸ごと置き換えるのではなく、outgoing record construction前、
merge後、materialization override、delete handlingの狭いphaseへ差し込む。Hookからcustom field
codecを登録することはできない。

## Conflict and deletion

libraryのdefault mechanismは次を提供する。

- local pendingがないrecordはserver versionをmergeする。
- local pendingがあるserver conflictはserver system fieldsを採用し、consumer policyの結果に応じて
  local valuesを再送またはserver valuesをmergeする。
- permanent validation failureとretryable transport failureを分ける。
- remote record deletionとzone deletionを別eventとして扱う。

どの値が勝つかはmodel／domain policyである。Tinycurveの初期adapterは現在と同じ
record-level local-pending-wins、remote deletion wins、CardEdge logical subtree deletionを維持する。
汎用packageがCard treeを知ることはない。

## Observation and diagnostics

`CloudDataSyncObservation`は`@Observable` read modelとしてstackが所有し、UIはtransport objectを
直接observeしない。

最低限、database scopeごとに次を公開する。

- phase: idle / fetching / sending。fetchとsendが重なる場合は両方を表せるcounted state。
- `isFetchingChanges`, `isSendingChanges`, `isSynchronizing`。
- last attempt／last successful fetch／last successful send。
- latest bounded error summary。
- known pending mutation countとstaged count。
- account／transport availability。
- optional diagnostic probe resultと取得時刻。

Point-Free SQLiteDataのように`willFetch`／`didFetch`、`willSend`／`didSend`をobservable countへ
投影するが、booleanだけをsync correctnessの判定には使わない。Tinycurveの
`VaultSyncObservation`で先に導入したdomain read modelを汎用化する。

診断用CloudKit record count probeは通常syncから独立させ、user actionまたはdebug-only cadenceで
実行する。asset payloadを取得せず、network usageとschema index dependencyを抑える。

## Error model

Errorは少なくとも次のcategoryへ分類する。

| Category | Example | Local write |
| --- | --- | --- |
| local store | schema/open/save failure | affected storeは不可 |
| account | signed out/restricted/could not determine | 継続、outbox保持 |
| transport | network/rate limit/service unavailable | 継続、retry |
| schema | unknown record/invalid field/deployed schema mismatch | 継続またはrecord quarantine |
| domain import | relationship/materialization invariant | record単位で隔離し診断 |
| permanent permission | zone/share access revoked | consumer lifecycle policyへ通知 |

`start()`のthrowだけで全状態を表さない。recoverable CloudKit errorはobservationへ記録し、
local stackをreadyのまま保つ。

## Schema evolution

- CloudKit record type／field key renameはmigrationであり、Swift symbol renameと同一視しない。
- Swift property rename時も`@CloudField`の明示wire keyを変更しない。
- Optional field追加は旧buildが安全に無視できるshapeを基本とする。
- Required field追加はnew record materializationとold client uploadの両方向を設計する。
- New record typeをold buildが受け取った場合は削除せず、diagnosticを残してskipする。
  New buildが過去changeを再取得できるようreplay generationをbumpする。
- Unknown outbox record typeはack扱いにせずquarantineし、user data lossにつながる自動削除をしない。
- Macro-generated manifestのgolden testで意図しないkey/type driftを検出する。
- SwiftData schema migrationとCloudKit wire migrationは別version axisとして扱う。

library-owned`@Model` typeを別moduleへ移すとSwiftData entity identityへ影響する可能性がある。
`PendingMutation`／`SyncMetadata`移行はcompileだけでなく、existing store openとrow preservationを
spikeで確認してから行う。Tinycurveはpre-releaseでも、CloudKit wire compatibilityは維持する。

## Concurrency and process boundaries

- Stack/transport lifecycleはactor-isolatedにする。
- Storeごとのbackground importはstable `ModelContainer`から作る`ModelActor`で行う。
- SwiftUIのmain contextとsync actor contextを共有しない。
- 1process内で同じstore URLに複数`ModelContainer`を作らない。
- App、Share extension、App Intentは別processなので、cross-process lockとactivation時outbox rescanを
  consumer store policyとして維持する。
- Remote import transaction中でlocal mutation callbackを発火しない。
- Actor reentrancyでstate-updateがremote importを追い越さないよう、engine delegate eventはFIFOで
  drainし、各eventのlocal commit完了後に次eventを処理する。
- Cancellation、engine replacement、account change後のstale callbackを明示的に無効化する。

## Tinycurve ownership after extraction

| Concern | `CloudKitData` | `JournalVault` | `JournalVaultCloudKit` |
| --- | --- | --- | --- |
| SwiftData + CloudKit field definition | generated from `@Model` | model annotations | no |
| ModelContainer registry mechanics | yes | vault paths／catalog lookup | no |
| Pending mutation／metadata mechanics | yes | domain transaction calls | transport staging |
| CKSyncEngine private/shared lifecycle | yes | no | container identifier／environment |
| Zone routing mechanism | yes | VaultID／ownership contract | CK zone mapping |
| Unknown zone materialization | callback | `VaultCatalogStore` | callback wiring |
| Scalar record mapping | generated | exceptional normalization only | no |
| CKAsset | lifecycle hook | vault media policy contract | CKAsset adapter |
| Relationship repair | hook phase | Card/Edge/Attachment rules | callback wiring |
| Conflict/deletion policy | mechanism | Tinycurve policy | CK failure translation |
| Share／Shared with You／Pulse retention | no | domain policy | CloudKit operations |
| Observable transport activity | yes | UI-facing projection | event translation |

`CloudKitVaultSyncEngine`のうちengine construction、delegate event handling、state envelope、
outbox staging、generic observationはpackageへ移す。Vault discovery、share、Activity retention、Pulse、
relationship repairはapp側へ残す。単に1925行のtypeを別moduleへ移動することは抽出完了ではない。

## Migration plan

### Phase 0: macro composition spike — feasibility verified

- Xcode 26.6／Apple Swift 6.3.3で`@Model` + `@CloudSynced`を同じclassへ付けてcompileした。
- explicit `@CloudField`を持つstored primitive／optional、`@CloudLocal`、custom domain typeを返す
  computed property、`@Transient`、`@Relationship`を同じmodelへ含めた。
- generated materialization initializerを実行し、SwiftData `ModelContainer` round tripを確認した。
- custom `Codable` stored type、UUID user field、unclassified persisted property、computed
  `@CloudField`、local default不足がfocused compile-time errorになることを確認した。
- Production package化では、このspikeをmacro expansion golden testsとdiagnostic fixturesへ移し、
  supported Xcode matrixのregression gateとして維持する。

### Phase 1: package and schema foundation

- `Packages/CloudKitData`を追加する。
- packageには具体的なSwiftData `@Model`を置かず、consumer-owned model contractだけを提供する。
- transport-neutralなprimitive descriptor／snapshot、marker、type-erased registration、
  `CloudDataSchema`を実装する。
- `CloudKit`をimportするtransport、store、outbox、sync、observation targetはまだ追加しない。
- public/generated APIがCloudKit SDK型を露出しないことをAPI testで固定する。
- Existing CloudKit field namesをgolden manifestへ固定する。
- Phase 0 spikeをproduction macro expansion、diagnostic、runtime testへ移す。
- このphaseではTinycurve production modelとruntime ownerを切り替えない。

### Phase 2: stack runtime foundation

- `CloudKitDataStack` targetを追加し、generic store registry、system models、engine state、
  private/shared engine lifecycleをpackage内で実装する。
- 同一transaction outbox、startup reseed、staging、ack race、offline recovery、observationを
  package fixtureでtestする。
- Public APIがCloudKit SDK型を露出せず、Tinycurve runtimeへまだ接続しない。

### Phase 3: first generated record vertical slice

- `Card`を最初のvertical sliceにし、primitive-compatible fieldsはcurrent wrapper／mapperとの
  record parityを、`location`はlegacy readとadditive write migrationをtestする。

### Phase 4: generated mapping

- Simple recordsから順に`@CloudSynced`へ移す。
- Generated encode／merge／materializeをcurrent mapper parity testsで検証する。Primitive-only
  contractによりshapeを変えるfieldは、parity扱いにせずversioned migration fixtureで固定する。
- `VaultCloudKitSchema.records`と`VaultRecordType`のregistry責務をgenerated schemaへ移す。
- 移行中はold/new mapperの二重writeをせず、record type単位でownerを1つにする。

### Phase 5: stack integration

- `VaultContentStore` writeをstack transactionへ接続する。
- Cross-process activationとexisting Tinycurve store migrationをtestする。
- `JournalVaultRuntime`を1つの`CloudKitDataStack` setupへ置き換える。

### Phase 6: complex domain adapters

- AttachmentResource asset lifecycleをhookへ移す。
- Relationship repair、placeholder、logical delete、Activity/Pulse policyをadapterへ接続する。
- Private/shared zone、share acceptance、recoveryの既存behaviorを維持する。

### Phase 7: old API removal

- `CardRecord`等のwrapper filesを削除する。
- `VaultRecordMapper`のgenerated field mapping部分を削除する。
- 手書き`VaultCloudKitSchema`の重複manifestを削除する。
- `CloudKitRecordTransport`、`@CloudKitRecord`、`@CKField`、`CKFieldMacro`を削除する。
- `CKFieldBridge`、`CKLocationValue`を含むcustom codec surfaceを削除する。
- `CloudKitSupport` packageを削除し、必要なprimitive descriptorは`CloudKitData`へ一本化する。
- Repository-wide scanで旧macro／wrapper referenceが0件であることを確認する。

## Verification requirements

### Macro

- expansion golden tests。
- invalid target、duplicate key、missing identity、unsupported type diagnostics。
- `@Model` composition tests。
- markerがaccessor/storageを生成しないこと。

### Mapping

- supported primitive valueごとのrecord read/write round trip。
- unsupported custom typeとcodec引数がcompile-time diagnosticになること。
- optional absent、unknown field、required missing behavior。
- system-fields reconstructionとchange-tag preservation。
- current Tinycurve primitive fieldsとのfield-by-field parity。
- legacy `location: CLLocation` fixtureのread、additive latitude／longitude write、partial pair rejection。

### Persistence and outbox

- local model mutationとpending rowのatomicity。
- save/delete coalescing。
- crash前enqueue後のstartup reseed。
- ackと新local revisionのrace。
- remote importがoutboxへping-pongしないこと。
- existing storeをsystem model module移動後も開けること。

### Transport

- private/shared engine isolation。
- multiple zones/stores routing。
- engine state envelope compatibility reset。
- offline start、account unavailable、network retry。
- stale delegate callback rejection。
- unknown record／zone behavior。

### Tinycurve integration

- Card／Edge／Attachment／Resource parity。
- CKAsset upload/downloadとfile observation。
- out-of-order relationship repair。
- invite issuance/acceptance、vault recovery、zone deletion。
- observable fetch/send statusとpending depth。
- signed two-account device verificationは従来どおりrelease gateとして残す。

## Acceptance criteria

- Simple synced modelのraw propertyとstable CloudKit keyはSwiftData `@Model`内の
  `@CloudField` declarationに1回だけ定義される。
- Simple model追加では各synced propertyへ明示`@CloudField`を書くが、wrapper、mapper、
  manual schema、record type registryは追加しない。
- `@CloudField`はprimitive whitelist外のstored typeを受理せず、custom codec APIが存在しない。
- Enum、typed identifier、`Coordinate`などのdomain typeはsynced raw propertyから作るcomputed
  propertyであり、CloudKit manifestには現れない。
- SwiftData schemaとCloudKit registryが同じ`CloudDataSchema` model listから作られる。
- `CloudKitData`のpublic/generated APIと`JournalVault`のpublic APIにCloudKit SDK型が現れず、
  Tinycurve feature/UI層に直接`import CloudKit`がない。
- Productionとoffline preview/testが同じ`CloudKitDataStack` setup APIを使う。
- Local storeはCloudKit unavailableでも開き、sync対象writeをdurable outboxへcommitできる。
- Existing Tinycurve CloudKit record type／identityとprimitive-compatible field keyがmigration中に
  変わらない。`location`のような非互換fieldはadditive migrationとlegacy readerを個別に仕様化する。
- Private/shared、multi-vault、asset、relationship、share behaviorの既存testsとmanual gatesを維持する。
- Observationがfetch/send activity、pending depth、last success/errorを公開し、global convergenceを主張しない。
- Current `@CKField`、`@CloudKitRecord`、transport wrapper files、重複schema mappingが0件になる。
- Git design spec、Notion Technical Specification、implementation task、durable Decisionsが同期される。

## Open questions before implementation

1. Source defaultを持てないlocal／relationship invariant向けfactory hookをtype-level protocolに
   するか、schema registration時のclosureにするか。
2. Library system modelsを最初にmodule移動するか、adapter経由で段階移行するか。
3. Existing `VaultContentStore` transaction APIをどこまで維持し、package writer surfaceを
   publicにするか。
4. Current `Card.location`を`locationLatitude`／`locationLongitude`へ移す際のbackfill時期と、
   legacy `location` readerを削除できるrelease条件。

これらは実装を開始してから偶然決めず、確認済みのPhase 0 boundaryとTinycurve record parityを見て
Technical Specificationを`Draft`から次のstatusへ進める前に確定する。

## References

- [Apple: Deciding whether CloudKit is right for your app](https://developer.apple.com/documentation/cloudkit/deciding-whether-cloudkit-is-right-for-your-app)
- [Apple: CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine)
- [Apple: CKRecord supported data types](https://developer.apple.com/documentation/cloudkit/ckrecord)
- [Apple: SwiftData Schema](https://developer.apple.com/documentation/swiftdata/schema)
- [Apple: Preserving your app's model data across launches](https://developer.apple.com/documentation/swiftdata/preserving-your-apps-model-data-across-launches)
- [Swift Evolution SE-0389: Attached Macros](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0389-attached-macros.md)
- [Point-Free SQLiteData SyncEngine](https://github.com/pointfreeco/sqlite-data/blob/main/Sources/SQLiteData/CloudKit/SyncEngine.swift)
