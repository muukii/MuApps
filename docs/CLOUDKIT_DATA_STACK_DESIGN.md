# SwiftData + CloudKit Data Stack 設計仕様

- Status: Draft — Phase 3 package relationship and asset vertical slices implemented
- Last updated: 2026-08-30
- Scope: reusable persistence / sync foundation
- Initial consumer: Tinycurve `JournalVault`

この文書は、SwiftDataをlocal persistence、CloudKitをremote transportとして使う
アプリ向けの再利用可能なdata stackを定義する。

Tinycurve固有の現在／目標architectureは
[`Apps/Journal/docs/VAULT_SYNC_DESIGN.md`](../Apps/Journal/docs/VAULT_SYNC_DESIGN.md)
がsource of truthである。この文書は、その中から他アプリでも同じ意味を持つ
model mapping、schema、transactional outbox、CKSyncEngine lifecycle、observationを
独立libraryへ抽出するためのcontractを扱う。

ここにあるAPI名とコード例はtarget APIである。`CloudKitData`のschema/macro foundation、
`CloudKitDataStack`のpackage-only runtime foundation、zone-domain／relationship metadata、
durable out-of-order repair、property-level asset slotとdurable transferは実装済みで、
Tinycurveへの接続はまだ行わない。

## Tracking

- [Notion SPEC-23: SwiftData + CloudKit Data Stack](https://app.notion.com/p/3ca18017d4c181e39e8ad921813d4d56)
- [Notion TASK-89: Specify integrated SwiftData + CloudKit data stack](https://app.notion.com/p/3ca18017d4c181c99dececb7a572f490)
- [Notion TASK-95: Implement CloudKitDataStack package runtime](https://app.notion.com/p/3cb18017d4c1812eb9eff88131c467b0)
- [Notion Task: Implement CloudKitData asset slots and durable transfer](https://app.notion.com/p/3cb18017d4c181bfb563d46f9d3b2e8a)
- [ADR-24: Use SwiftData models as the canonical source for explicit CloudKit sync](https://app.notion.com/p/3ca18017d4c18154b85fc2caf06ff567)
- [ADR-25: Unify SwiftData and CloudKit setup while keeping readiness independent](https://app.notion.com/p/3ca18017d4c18102aa77e607453a041b)
- [Decision: Represent CKAsset as property-level asset slots with package-owned transfer](https://app.notion.com/p/3cb18017d4c181ffbed1d01aa30227eb)

## 決定の要約

1. SwiftData `@Model`をlocal／CloudKit両方の唯一のauthoring sourceにする。
2. `@CloudSynced(recordType:zoneDomain:)`がCloudKit descriptor、primitive field mapping、merge、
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
8. Packageはasset transferのdurable staging／retry／ackとrelationshipのzone validation／
   unresolved repair mechanismを持つ。Filesystem配置、tree invariant、placeholder、share、
   domain conflict／deletion policyはconsumer adapterに残す。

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
- Modelのlogical zone domainをsource上へ明示し、relationshipのstatic domainとruntime routeを
  server requestより前に検証する。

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
| `JournalVaultCloudKit` | container／zone routing、asset filesystem、relationship domain rule、share、conflict／deletion policyを接続するadapter |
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
@CloudSynced(recordType: "Card", zoneDomain: "vault")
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
- `@CloudRelationship(...)`を付けた、remote identityを保持するrelationship source field。
- `@CloudRecordName`を付けたrecord identity。
- `@CloudLocal`を付けたlocal-only persisted field。
- SwiftData `@Relationship`または`@Transient`として既に分類されたproperty。

Unannotated persisted scalar propertyは暗黙に同期もlocal-onlyにもせず、macro diagnosticで
compileを止める。`static`と通常のcomputed propertyはpersisted field classificationの対象外とし、
`@CloudField`をcomputed propertyへ付けることも禁止する。Scalar同期shapeは必ずstored raw propertyとして
source上に現れなければならない。唯一のmetadata-only exceptionとして、read-only computed
`CloudAssetSlot` propertyへ`@CloudAsset("stableServerKey")`を付けられる。このproperty自体は
SwiftDataにもCloudKit scalar snapshotにも保存されない。

CloudKit field keyはSwift property名から一切推測しない。Scalarは`@CloudField`、relationshipは
`@CloudRelationship`、assetは`@CloudAsset`の第1引数へstable keyを必ず書く。Swift propertyを
renameしてもannotationのkeyを変えない限りwire schemaは変わらない。

### Marker macros

| Marker | Meaning |
| --- | --- |
| `@CloudRecordName` | stable `CKRecord.ID.recordName`を作るidentity property |
| `@CloudField("...")` | required stable field key。Property typeはlibrary-defined primitive whitelistに限る |
| `@CloudRelationship("...", target:local:requirement:)` | explicit wire key、target model、local relationship、解決要件を持つString identity field |
| `@CloudAsset("...")` | explicit wire keyとconsumer logical identityを持つread-only computed `CloudAssetSlot` |
| `@CloudLocal` | SwiftDataにはpersistするがCloudKitへ送らないproperty |
| `@CloudField("...", index: .queryable)` / `index: .sortable` | deployed schemaへ期待するindexをmanifestに記録するrare override |

これらのproperty markerはstorageやaccessorを生成しない。`@CloudAsset`だけはconsumerが書いた
read-only computed propertyをasset slot registrationとして読み、それ以外はstored propertyを
computed propertyへ変えない。`@CloudSynced`がoriginal source syntaxから読むmetadataとしてだけ働く。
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

- stable record type、zone domain、field／relationship／asset descriptorを持つ`CloudModelDescriptor`。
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
`Double`へ分解する。Relationshipは`@CloudRelationship`で分類したstable raw identifierを
source of truthにし、assetはprimitive snapshotとは別のasset slot／lifecycle contractで扱う。

現行Tinycurveの`Card.location: Coordinate?`とCloudKitの`location: CLLocation`はこのcontractに
適合しない。Target modelはadditiveなprimitive fieldsへ移し、既存`location` recordを読む必要が
ある期間だけJournal側にmigration readerを置く。これはgeneric codec APIとしてpackageへ公開せず、
migration完了後に削除する。Production schema上の旧fieldは破壊的に削除しない。

## Zone domain and relationship metadata

### Static zone domain

具体的な`CKRecordZone.ID`はvault instance、database scope、share ownerで実行時に決まるため、
model macroへzone nameやownerを埋め込まない。代わりに`@CloudSynced`はstable literalの
`zoneDomain`を必須metadataとして持つ。

```swift
@Model
@CloudSynced(recordType: "CardEdge", zoneDomain: "vault")
public final class CardEdge {
  @CloudRecordName
  public var id: UUID

  @CloudRelationship(
    "cardID",
    target: Card.self,
    local: \CardEdge.card,
    requirement: .eventuallyRequired
  )
  var cardRecordName: String

  public var card: Card?
}
```

`zoneDomain`はconcrete routeではなく、同じrecord graphへ所属できるmodel typeのlogical partitionで
ある。同じ`Card` typeを複数vaultのprivate／shared custom zoneへ保存しても、すべて
`"vault"` domainである。Initial `CloudDataSchema`はsynced modelが1つのnonempty domainだけを
宣言することを要求し、別domainは別schema／stackとして構成する。これにより現在の
「1 local store = 1 exact remote zone」というrouting contractを曖昧にしない。

各`CloudDataStoreConfiguration.remoteZone`がschemaのlogical domainをdatabase scope、zone name、
ownerを含む具体的な`CloudDataRemoteZone`へbindする。Macro metadataはこの実行時routeを代替しない。

### Relationship representation

Initial relationship contractは次に限定する。

- Remote source of truthは`String`／`String?`のstable target record nameである。
- `@CloudRelationship`自身が明示wire keyを持ち、同じpropertyへ`@CloudField`を重ねない。
- Target model typeとlocal to-one relationship key pathをsource上で明示する。
- To-many collectionは子側to-one relationshipのSwiftData inverseとして作り、reference arrayを
  initial contractに含めない。
- `.eventuallyRequired`は「import時にtargetが先に存在する」という意味ではない。Source rowとraw
  identityを先にmaterializeでき、local relationshipは一時的に`nil`を許す。
- Package-owned unresolved relationship rowがsource／field／target identityをdurableに保持し、
  fetched batch後、target import後、startup rescanでgenerated typed repairを再試行する。
- Cycle、same-vault domain invariant、placeholder作成、subtree deletionなどはrepair後のconsumer
  policyで検証する。

CloudKit fetched changeの順序は保証されないため、受信した1recordの中だけでrelationship完成を
要求しない。Sourceまたはtarget deletion時は対応するunresolved rowを同じlocal transactionで
除去する。

`CKRecord.Reference`を将来追加する場合は、`.recordName`とは異なるexplicit storage modeにする。
Same database／same concrete zone、target-firstまたはsame-batch save、`deleteSelf` cascade、share
parentの制約をdescriptorへ記録し、SwiftData delete ruleから推測しない。Initial Tinycurve migrationは
既存wire parityを守るため`.recordName`を使う。

### Validation layers

Validationはmacroだけへ集約せず、情報が揃う境界ごとに行う。

1. Macro diagnostic: nonempty literal key／zone domain、canonical `String` identity、target／local
   declaration、unsupported to-many shapeを検証する。
2. `CloudDataSchema` construction: target registration、field-key collision、source／target
   `zoneDomain`一致、1schema 1domain、storage／delete action combinationをfail fastする。Attached
   macroは別typeのexpanded metadataを直接読めないため、cross-model validationはここで行う。
3. `CloudKitDataStack` runtime: relationship resolutionをsourceと同じstore／`ModelContext`内へ閉じ、
   別database scope、zone name、ownerのstoreから同じrecord nameを誤って結合できない構造にする。

`zoneDomain`、relationship key／target／storage／requirementはcompatibility fingerprintへ含める。
Metadata driftでengine stateを再利用しないが、local contentやoutboxを暗黙に移動／削除はしない。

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
- empty／mixed zone domainとsource／target zone-domain mismatch。
- relationship keyとprimitive field keyのcollision。
- unsupported to-many relationshipとinvalid storage／delete action combination。
- system modelとのSwiftData entity-name collision。

### Compatibility values

schemaは2つの異なるcompatibility valueを持つ。

| Value | Generated? | Purpose |
| --- | --- | --- |
| wire schema fingerprint | Yes | record type、zone domain、field／relationship key、kind、target、storage、index expectationのdrift検出 |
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
3. Incoming assetがあればpackage-owned stagingへ退避し、再play可能なtransfer workを作る。
4. Existing modelをrecord nameでfetchし、generated mergeまたはraw relationship identityを含む
   materializationを行う。
5. Packageがtyped relationship repairを試行し、consumer hookがdomain invariantとasset installを扱う。
6. Sync-owned transactionとしてmodel、unresolved work、server system fieldsを保存し、outboxを作らない。
7. Asset installとtransactionが成功したeventだけengine state tokenを進める。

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
- zone-domain／relationship descriptorとtyped repair operation。
- property-level asset descriptorとtyped slot reader。
- descriptor／manifest。

### Package-owned asset mechanics

Assetはprimitive field codecではなく、record fieldに付属する再実行可能なtransfer operationとして
扱う。Public boundaryはCloudKit SDK型を露出せず、consumerは`CKAsset`そのものを受け取らない。
Model sourceではproperty-levelのread-only computed markerを使う。

```swift
@CloudAsset("file")
var fileAsset: CloudAssetSlot {
  CloudAssetSlot(localIdentifier: "\(id.uuidString)/file")
}
```

Macroはexplicit literal key、exact `CloudAssetSlot` type、read-only computed shapeを検証し、
descriptorとtyped key-path readerを生成する。同じmodelに複数slotを宣言でき、scalar／relationship／
asset間のduplicate keyはschema construction前に拒否する。`localIdentifier`はconsumer filesystemの
logical identityであり、CloudKitへ送信しない。

- Outgoing stateは`preserve`／`replace`／`remove`の3値を持つ。Local fileがないことをremote field clearと
  推測しない。`CloudDataTransaction`へslotごとのintentを明示し、`preserve`は新しいasset変更を
  enqueueしない。既にdurableなreplacement／removalはscalar editと一緒にcarry forwardする。
- `replace`はtransactionの前に`CloudDataStore.prepareAssetReplacement(for:at:)`で準備する。Packageが
  `CloudDataAssetStore.materializeOutgoing`へimmutable destinationを渡し、consumerがsourceをcopyする。
  Transactionはopaque prepared tokenをstore、record、field、pending mutation revisionへ紐付けてdurableに
  commitする。Matching save acknowledgementまで保持してrestartで再利用し、older acknowledgementが
  newer stagingを消さない。
- Incoming `CKAsset.fileURL`はsystem stagingからpackage-owned stagingへ先にcopyする。Local model mergeと
  durable install rowを同じSwiftData saveでcommitした後、`CloudDataAssetStore.installIncoming`を
  idempotentに実行する。Installer完了前はengine state tokenを進めず、失敗したrowとpackage fileを
  startupでreplayする。Installer実行中にnewer remote valueが同じslotをsupersedeしても、old package
  fileは実行中hookが戻るまで保持し、その後newer revisionを順にinstallする。
- Remote record tombstoneは、local pending mutationがrecordを明示的に再作成していない場合、modelを
  deleteする同じSwiftData saveで全declared slotのdurable `.remove` workを作る。Consumer removalが
  完了するまでengine state tokenを進めず、失敗時はstartup replayする。
- Consumer asset storeはlogical asset identityからupload sourceを解決し、package-owned incoming fileを
  final destinationへcopyし、product policyに従ってold local fileをcleanupする。Packageはvault media
  directory名、file extension、retention policyを知らない。Incoming package fileはmoveしてはならない。
- Remote record deletion、asset replacement、local source missing、download install failureを別event／
  error categoryとして扱う。FilesystemとSwiftDataをatomic transactionとは呼ばず、durable stagingと
  idempotencyでcrash recoveryを成立させる。

### Consumer-owned hooks

次はdomain semanticsまたはfilesystem contextを必要とするため、明示hookとして残す。

- Asset identityからvault固有source／destination URLを解決し、final file cleanup policyを適用する処理。
- Generic relationship repair後のcycle、same-vault、placeholder、tree topology validation。
- placeholder rowを作るかrecordをrejectするかの判断。
- immutable Activityのようなappend-only materialization。
- field-wise／record-wise conflict policy。
- logical delete、subtree delete、physical cleanup。
- unknown zoneのcatalog materialization。
- zone-wide share、participant、subscription、notification policy。

Hookはgenerated scalar mappingやpackage-owned retry stateを丸ごと置き換えるのではなく、asset
source／install、generic relationship repair後、materialization override、delete handlingの狭いphaseへ
差し込む。Hookからcustom field codecを登録することはできない。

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
| CKAsset | durable transfer staging／retry／ack | vault media identity／retention policy | source／install／cleanup callback wiring |
| Relationship repair | zone descriptor／unresolved queue／typed repair | raw identity、SwiftData relationship、Card/Edge/Attachment rules | post-repair policy wiring |
| Conflict/deletion policy | mechanism | Tinycurve policy | CK failure translation |
| Share／Shared with You／Pulse retention | no | domain policy | CloudKit operations |
| Observable transport activity | yes | UI-facing projection | event translation |

`CloudKitVaultSyncEngine`のうちengine construction、delegate event handling、state envelope、
outbox staging、generic observationはpackageへ移す。Vault discovery、share、Activity retention、Pulse、
relationship domain policyはapp側へ残す。単に1925行のtypeを別moduleへ移動することは抽出完了ではない。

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

### Phase 3: asset and relationship package vertical slices — implemented

- `zoneDomain`と`@CloudRelationship` metadataをdescriptor／schema validationへ追加した。
- `CardEdge`相当fixtureでsame-domain、missing target、out-of-order import、startup repair、delete cleanupを
  package testへ固定した。
- `AttachmentResource`相当fixtureで2つのasset slot registration、preserve／replace／remove、durable
  outgoing staging、incoming system-file capture、install failureのrestart replay、matching revision
  acknowledgement cleanupをpackage testへ固定した。
- Macro／schema／stack runtimeの3段validationを固定した。次はproduction modelを接続するが、
  package-only proofはlive CloudKit containerやTinycurve filesystem policyの実証ではない。

### Phase 4: first generated record vertical slice

- `Card`を最初のvertical sliceにし、primitive-compatible fieldsはcurrent wrapper／mapperとの
  record parityを、`location`はlegacy readとadditive write migrationをtestする。

### Phase 5: generated mapping

- Simple recordsから順に`@CloudSynced`へ移す。
- Generated encode／merge／materializeをcurrent mapper parity testsで検証する。Primitive-only
  contractによりshapeを変えるfieldは、parity扱いにせずversioned migration fixtureで固定する。
- `VaultCloudKitSchema.records`と`VaultRecordType`のregistry責務をgenerated schemaへ移す。
- 移行中はold/new mapperの二重writeをせず、record type単位でownerを1つにする。

### Phase 6: stack integration

- `VaultContentStore` writeをstack transactionへ接続する。
- Cross-process activationとexisting Tinycurve store migrationをtestする。
- `JournalVaultRuntime`を1つの`CloudKitDataStack` setupへ置き換える。

### Phase 7: complex domain adapters

- AttachmentResourceのpackage transfer mechanismをvault media resolver／retention policyへ接続する。
- Generated relationship repairをplaceholder、logical delete、Activity/Pulse policyへ接続する。
- Private/shared zone、share acceptance、recoveryの既存behaviorを維持する。

### Phase 8: old API removal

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
- empty／nonliteral zone domain、invalid relationship identity／target／local key path diagnostics。
- `@Model` composition tests。
- markerがaccessor/storageを生成しないこと。

### Mapping

- supported primitive valueごとのrecord read/write round trip。
- unsupported custom typeとcodec引数がcompile-time diagnosticになること。
- optional absent、unknown field、required missing behavior。
- system-fields reconstructionとchange-tag preservation。
- current Tinycurve primitive fieldsとのfield-by-field parity。
- legacy `location: CLLocation` fixtureのread、additive latitude／longitude write、partial pair rejection。

### Relationship

- Same-domain target registrationとmixed-domain rejection。
- To-one raw identity materialization、out-of-order target import、batch後／startup repair。
- Source／target deleteとunresolved row cleanup。
- Two-store fixtureで別のexact runtime routeにある同一record nameを解決対象にしないこと。
- To-many direct mappingとinvalid CKReference／parent delete action diagnostics。

### Asset

- Preserve／replace／removeの3-state behavior。
- Upload copyのdurable staging、restart retry、matching revision acknowledgement cleanup。
- Fetched temporary fileのpackage staging、idempotent install、failure replay。
- Asset replacement／record deletion後のconsumer cleanup callback。
- Missing local sourceとretryable transport failureの区別。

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
- `zoneDomain`とrelationship targetがgenerated manifestへ現れ、schema constructionがcross-domain
  relationshipをserver request前にrejectする。
- Asset fieldのabsenceはclearと推測せず、preserve／replace／removeを明示し、matching revisionの
  acknowledgementだけがpackage stagingをcleanupする。
- Private/shared、multi-vault、asset、relationship、share behaviorの既存testsとmanual gatesを維持する。
- Observationがfetch/send activity、pending depth、last success/errorを公開し、global convergenceを主張しない。
- Current `@CKField`、`@CloudKitRecord`、transport wrapper files、重複schema mappingが0件になる。
- Git design spec、Notion Technical Specification、implementation task、durable Decisionsが同期される。

## Open questions before app integration

1. Source defaultを持てないlocal invariant向けfactory hookをtype-level protocolにするか、
   schema registration時のclosureにするか。Relationshipはraw identityの先行materializationと
   durable repairをdefaultにする。
2. Existing `VaultContentStore` transaction APIをどこまで維持し、package writer surfaceを
   publicにするか。
3. Current `Card.location`を`locationLatitude`／`locationLongitude`へ移す際のbackfill時期と、
   legacy `location` readerを削除できるrelease条件。

これらはapp integration中に偶然決めず、確認済みのpackage boundaryとTinycurve record parityを見て
Technical Specificationを`Draft`から次のstatusへ進める前に確定する。

## References

- [Apple: Deciding whether CloudKit is right for your app](https://developer.apple.com/documentation/cloudkit/deciding-whether-cloudkit-is-right-for-your-app)
- [Apple: CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine)
- [Apple: CKRecord supported data types](https://developer.apple.com/documentation/cloudkit/ckrecord)
- [Apple: CKRecord.Reference](https://developer.apple.com/documentation/cloudkit/ckrecord/reference)
- [Apple: CKAsset](https://developer.apple.com/documentation/cloudkit/ckasset)
- [Apple: CKSyncEngine fetched record-zone changes](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5/event/fetchedrecordzonechanges)
- [Apple: SwiftData Schema](https://developer.apple.com/documentation/swiftdata/schema)
- [Apple: Preserving your app's model data across launches](https://developer.apple.com/documentation/swiftdata/preserving-your-apps-model-data-across-launches)
- [Swift Evolution SE-0389: Attached Macros](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0389-attached-macros.md)
- [Point-Free SQLiteData SyncEngine](https://github.com/pointfreeco/sqlite-data/blob/main/Sources/SQLiteData/CloudKit/SyncEngine.swift)
