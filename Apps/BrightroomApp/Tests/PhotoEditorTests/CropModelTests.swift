import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import SwiftUI
import Testing

@testable import PhotoEditor

/// Crop mode in the editor model, without a window: entering and leaving it,
/// what an action while cropping has the canvas write first, the rotations
/// in and outside crop mode, the crop panel's state against the guide the
/// canvas reports, the straighten slider's operations, and what crop mode
/// turns off. A fake canvas stands in for `ImageEditorCanvas`: what the
/// canvas writes for each operation is Brightroom's to test.
@MainActor
struct CropModelTests {

  typealias Host = PhotoEditorModelTests.Host

  /// Canvas commands that record what the model asks of the canvas. Applying
  /// writes `pendingCrop`, an operation in progress, through the model's
  /// canvas binding, as the canvas does.
  @MainActor
  final class FakeCanvas {

    enum Command: Equatable {
      case zoom
      case resetCrop
      case rotateCounterclockwise
      case rotateClockwise
      case applyPendingCrop
    }

    private(set) var commands: [Command] = []

    /// The crop of an operation in progress on the canvas, which applying
    /// writes once.
    var pendingCrop: CropFeature?

    private let model: PhotoEditorModel
    private let host: Host

    init(model: PhotoEditorModel, host: Host) {
      self.model = model
      self.host = host
      model.canvasCommands = canvasCommands
    }

    private var canvasCommands: CanvasCommands {
      CanvasCommands(
        zoomIn: { [weak self] in self?.commands.append(.zoom) },
        zoomOut: { [weak self] in self?.commands.append(.zoom) },
        zoomToFit: { [weak self] in self?.commands.append(.zoom) },
        zoomToFraction: { [weak self] _ in self?.commands.append(.zoom) },
        resetCrop: { [weak self] in self?.commands.append(.resetCrop) },
        rotateCounterclockwise: { [weak self] in self?.commands.append(.rotateCounterclockwise) },
        rotateClockwise: { [weak self] in self?.commands.append(.rotateClockwise) },
        applyPendingCrop: { [weak self] in self?.applyPendingCrop() }
      )
    }

    private func applyPendingCrop() {
      commands.append(.applyPendingCrop)
      guard let pendingCrop else {
        return
      }
      self.pendingCrop = nil
      var changed = host.document
      changed.feature.crop = pendingCrop
      model.canvasBinding(for: host.binding).wrappedValue = changed
    }
  }

  /// The oriented size of the fixtures' image: portrait, 20 × 40.
  private static let imageSize = Fixtures.rotatedJPEGSize

  /// The image's own aspect ratio, 1:2.
  private static let original = AspectRatio(imageSize)

  private static let sixteenByNine = AspectRatio(width: 16, height: 9)

  /// A crop of part of the image, unturned and level.
  private static let partialCrop = CropFeature(
    topLeftRect: CGRect(x: 2, y: 4, width: 16, height: 12),
    imageSize: imageSize
  )

  /// A feature with an adjustment and a preset, so the actions have something
  /// to write.
  private static var edited: ImageEditorFeature {
    var feature = Fixtures.plain
    feature.effects.saturation = SaturationFeature(value: 0.5)
    feature.effects.preset = FilterFeature(name: "Warm", id: "warm", effects: [AnyImageEffect(BrightnessFeature(value: 0.1))])
    return feature
  }

  private func makeEditor(
    _ feature: ImageEditorFeature = Fixtures.plain,
    analyze: @escaping @Sendable (PhotoEditorModel.AnalysisRequest) async -> PhotoEditorModel.AnalysisResult? = { _ in nil }
  ) throws -> (host: Host, model: PhotoEditorModel, canvas: FakeCanvas) {
    let host = Host(try Fixtures.makeDocument(feature: feature))
    let model = PhotoEditorModel(documentAtStart: host.document, analyze: analyze)
    return (host, model, FakeCanvas(model: model, host: host))
  }

  /// The guide the canvas reports for `crop` under `lock`, at rest.
  private static func guide(_ crop: CropFeature, lock: AspectRatio?) -> ImageEditorCanvas.CropGuide {
    ImageEditorCanvas.CropGuide(
      pendingCrop: crop,
      canvasBounds: CGRect(x: 0, y: 0, width: 600, height: 400),
      interaction: [],
      lockedAspectRatio: lock
    )
  }

  private func wait(
    until condition: () -> Bool,
    _ comment: Comment,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while condition() == false {
      try #require(ContinuousClock.now < deadline, comment, sourceLocation: sourceLocation)
      try await Task.sleep(for: .milliseconds(5))
    }
  }

  // MARK: - Entering and leaving

  @Test func `Entering crop mode writes the live value first, ends Show Original and the gray point, and stops the analysis`() async throws {
    let analyzer = PhotoEditorModelTests.Analyzer()
    let (host, model, canvas) = try makeEditor(analyze: { await analyzer.analyze($0) })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    model.requestAnalysis(.init(previewSource: previewSource, feature: host.document.feature))
    try await wait(until: { analyzer.inFlight == 1 }, "The analysis never ran.")
    let loop = try #require(model.analysisTask)
    model.beginGrayPointSampling()
    // A slider's arrow key held while C is pressed.
    model.preview(.slider(.exposure, 40), in: host.binding)
    model.setComparing(true)
    let live = model.displayedFeature(of: host.document)
    try #require(model.grayPointSampling == .waiting && model.isComparing)

    model.enterCrop(in: host.binding)
    #expect(model.isCropping)
    #expect(model.selectedTool == .crop)
    #expect(model.inspectorTool == .crop)
    #expect(model.canvasTarget == .crop)
    #expect(host.writes == 1)
    #expect(host.document.feature == live)
    #expect(model.isComparing == false)
    #expect(model.grayPointSampling == .off)
    #expect(model.analysisTask == nil)
    #expect(canvas.commands.isEmpty, "Nothing is pending on a canvas that was not editing the crop.")

    var undone = host.document
    undone.undo()
    #expect(undone.feature == Fixtures.plain, "The live value is a step of its own.")

    analyzer.answerAll(nil)
    await loop.value
  }

  enum Route: CaseIterable, Sendable {
    case adjust
    case cropToggle
    case cropKey
    case returnOrEscape
    case menuItem
    case hidingTheInspector
  }

  @Test(arguments: Route.allCases)
  func `Each route out of crop mode leaves it and ends the straighten slider's operation`(_ route: Route) throws {
    let (host, model, _) = try makeEditor()
    model.enterCrop(in: host.binding)
    model.previewStraightenAngle(5)
    try #require(model.crop.isStraightening)

    switch route {
    case .adjust:
      model.select(.adjust, in: host.binding)
    case .cropToggle, .returnOrEscape:
      model.leaveCrop()
    case .cropKey:
      model.toggleCrop(in: host.binding)
    case .menuItem:
      PhotoEditorCommands.Editor.Actions(model: model, document: host.binding).setCropping(false)
    case .hidingTheInspector:
      model.setInspectorPresented(false)
    }

    #expect(model.isCropping == false)
    #expect(model.canvasTarget == nil)
    switch route {
    case .hidingTheInspector:
      #expect(model.selectedTool == nil)
      #expect(model.inspectorTool == .crop, "The inspector hides with the crop panel.")
    case .adjust, .cropToggle, .cropKey, .returnOrEscape, .menuItem:
      #expect(model.selectedTool == .adjust, "Crop mode began from Adjust.")
      #expect(model.inspectorTool == .adjust)
    }
    // The canvas ends the edit at the angle it shows as crop editing ends;
    // the slider's late end changes nothing.
    #expect(model.crop.isStraightening == false)
    model.endStraightening(at: 20)
    #expect(model.crop.straightenAngle == .degrees(5))
    #expect(host.writes == 0)
  }

  @Test func `Leaving crop mode selects the tool selected when it began, and an editor can open in it`() throws {
    let (host, model, _) = try makeEditor()
    model.setInspectorPresented(false)
    model.toggleCrop(in: host.binding)
    #expect(model.selectedTool == .crop)
    model.toggleCrop(in: host.binding)
    #expect(model.selectedTool == nil, "The inspector was hidden when crop mode began.")

    model.select(.crop, in: host.binding)
    #expect(model.isCropping)
    model.setInspectorPresented(true)
    #expect(model.isCropping, "Showing the shown inspector changes nothing.")

    let opening = PhotoEditorModel(documentAtStart: host.document, selectedTool: .crop)
    #expect(opening.isCropping)
    #expect(opening.inspectorTool == .crop)
    opening.leaveCrop()
    #expect(opening.selectedTool == .adjust)
  }

  // MARK: - Actions while cropping

  enum Action: CaseIterable, Sendable {
    case revert
    case resetAdjustments
    case resetSection
    case sectionSwitch
    case preset
    case removeFilter
  }

  @Test(arguments: Action.allCases)
  func `An action while cropping has the canvas write a crop operation in progress first, as its own step`(_ action: Action) throws {
    let (host, model, canvas) = try makeEditor(Self.edited)
    model.enterCrop(in: host.binding)
    // An image move that has not settled yet.
    canvas.pendingCrop = Self.partialCrop

    let actions = PhotoEditorCommands.Editor.Actions(model: model, document: host.binding)
    switch action {
    case .revert:
      actions.revertToOriginal()
    case .resetAdjustments:
      actions.resetAdjustments()
    case .resetSection:
      actions.resetSection(.color)
    case .sectionSwitch:
      model.setSection(.color, isOn: false, in: host.binding)
    case .preset:
      model.selectPreset(FilterFeature(name: "Cool", id: "cool", effects: []), in: host.binding)
    case .removeFilter:
      actions.removeFilter()
    }

    #expect(canvas.commands == [.applyPendingCrop])
    #expect(host.writes == 2)
    var undone = host.document
    undone.undo()
    var moved = Self.edited
    moved.crop = Self.partialCrop
    #expect(undone.feature == moved, "Undo returns to the crop the operation wrote, before the action.")
    undone.undo()
    #expect(undone.feature == Self.edited)
  }

  /// What Command-Z and Shift-Command-Z do before the window's undo or redo
  /// runs (`UndoKeyMonitor`).
  @Test func `Before the window's undo or redo, crop mode has the canvas write a crop operation in progress as its own step`() throws {
    let (host, model, canvas) = try makeEditor(Self.edited)
    // Outside crop mode the canvas holds nothing.
    model.applyPendingCrop()
    #expect(canvas.commands.isEmpty)

    model.enterCrop(in: host.binding)
    // An image move that has not settled yet.
    canvas.pendingCrop = Self.partialCrop
    model.applyPendingCrop()
    #expect(canvas.commands == [.applyPendingCrop])
    #expect(host.writes == 1)
    var moved = Self.edited
    moved.crop = Self.partialCrop
    #expect(host.document.feature == moved)
    var undone = host.document
    undone.undo()
    #expect(undone.feature == Self.edited, "The window's undo then takes back the operation alone.")

    // With nothing in progress, nothing is written.
    model.applyPendingCrop()
    #expect(host.writes == 1)
  }

  @Test func `Outside crop mode an action asks the canvas for nothing`() throws {
    let (host, model, canvas) = try makeEditor(Self.edited)
    model.resetAdjustments(in: host.binding)
    model.revertToOriginal(in: host.binding)
    #expect(canvas.commands.isEmpty)
    #expect(host.writes == 2)
  }

  @Test func `Revert to Original returns the crop to the whole image and unlocks its aspect ratio, in and outside crop mode`() throws {
    var opened = Fixtures.plain
    opened.crop = CropFeature(
      topLeftRect: CGRect(x: 2, y: 4, width: 16, height: 9),
      imageSize: Self.imageSize,
      quarterTurn: .counterclockwise90,
      straightenRadians: 0.1
    )
    for isCropping in [true, false] {
      let (host, model, _) = try makeEditor(opened)
      model.enterCrop(in: host.binding)
      model.selectAspectRatio(.ratio(.sixteenByNine))
      try #require(model.lockedAspectRatio != nil)
      if isCropping == false {
        model.leaveCrop()
      }

      model.revertToOriginal(in: host.binding)
      #expect(host.document.feature.crop == Fixtures.wholeImageCrop)
      #expect(model.crop.aspectRatio.choice == .freeform)
      #expect(model.lockedAspectRatio == nil)
      #expect(model.isCropping == isCropping)
      #expect(host.writes == 1)
    }
  }

  // MARK: - Rotation

  @Test func `A rotation outside crop mode is one write that turns the output and the locked ratio`() throws {
    var opened = Fixtures.plain
    opened.crop = Self.partialCrop
    let (host, model, canvas) = try makeEditor(opened)
    // A 16:9 lock picked in crop mode stays after it.
    model.enterCrop(in: host.binding)
    model.selectAspectRatio(.ratio(.sixteenByNine))
    model.setAspectRatioOrientation(.landscape)
    model.leaveCrop()
    try #require(model.lockedAspectRatio == Self.sixteenByNine)

    model.rotate(.counterclockwise, in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature.crop.quarterTurn == .counterclockwise90)
    #expect(host.document.feature.crop.rect == Self.partialCrop.rect, "The selection keeps its pixels.")
    #expect(host.document.feature.crop.straightenRadians == Self.partialCrop.straightenRadians)
    #expect(model.lockedAspectRatio == Self.sixteenByNine.swapped(), "The lock turns with the output.")
    #expect(model.crop.aspectRatio.choice == .ratio(.sixteenByNine))
    #expect(canvas.commands.isEmpty, "Outside crop mode the canvas is not asked.")

    model.rotate(.counterclockwise, in: host.binding)
    #expect(host.document.feature.crop.quarterTurn == .counterclockwise180)
    #expect(model.lockedAspectRatio == Self.sixteenByNine)

    model.rotate(.clockwise, in: host.binding)
    #expect(host.writes == 3)
    #expect(host.document.feature.crop.quarterTurn == .counterclockwise90)
    #expect(model.lockedAspectRatio == Self.sixteenByNine.swapped())

    var undone = host.document
    undone.undo()
    #expect(undone.feature.crop.quarterTurn == .counterclockwise180, "Each rotation is a step of its own.")
  }

  @Test func `A rotation outside crop mode writes a live value first, as its own step`() throws {
    let (host, model, _) = try makeEditor()
    model.preview(.slider(.exposure, 40), in: host.binding)
    let live = model.displayedFeature(of: host.document)

    PhotoEditorCommands.Editor.Actions(model: model, document: host.binding).rotate(.clockwise)
    #expect(host.writes == 2)
    #expect(host.document.feature.crop.quarterTurn == .counterclockwise270)
    var undone = host.document
    undone.undo()
    #expect(undone.feature == live)
  }

  @Test func `A rotation in crop mode asks the canvas to turn the crop it shows, and writes nothing itself`() throws {
    let (host, model, canvas) = try makeEditor()
    model.enterCrop(in: host.binding)
    model.selectAspectRatio(.ratio(.fourByThree))
    let lock = model.lockedAspectRatio

    model.rotate(.counterclockwise, in: host.binding)
    model.rotate(.clockwise, in: host.binding)
    #expect(canvas.commands == [.rotateCounterclockwise, .rotateClockwise])
    #expect(host.writes == 0, "The canvas writes the turned crop.")
    #expect(model.lockedAspectRatio == lock, "The canvas turns the lock, and reports it.")
  }

  @Test func `The window's undo of a rotation outside crop mode turns the lock back, and in crop mode the canvas does`() throws {
    let (host, model, _) = try makeEditor()
    model.enterCrop(in: host.binding)
    model.selectAspectRatio(.ratio(.sixteenByNine))
    model.setAspectRatioOrientation(.landscape)
    model.leaveCrop()
    model.rotate(.counterclockwise, in: host.binding)
    // The editor's own write, as `.onChange(of:)` reports it.
    host.update(model)
    #expect(model.lockedAspectRatio == Self.sixteenByNine.swapped())

    host.document.undo()
    host.update(model)
    #expect(model.lockedAspectRatio == Self.sixteenByNine, "Crop mode next loads the unturned crop under the unturned lock.")
    host.document.redo()
    host.update(model)
    #expect(model.lockedAspectRatio == Self.sixteenByNine.swapped())

    // In crop mode the canvas turns its lock as it reloads the crop, and
    // reports it.
    model.enterCrop(in: host.binding)
    host.document.undo()
    host.update(model)
    #expect(model.lockedAspectRatio == Self.sixteenByNine.swapped())
  }

  @Test func `A quarter turn turned four times either way comes back, and each turns the output sideways or back`() {
    for direction in [PhotoEditorModel.RotationDirection.counterclockwise, .clockwise] {
      var turn = QuarterTurn.zero
      for _ in 0..<4 {
        let next = turn.turned(direction)
        #expect(next.isSideways != turn.isSideways)
        turn = next
      }
      #expect(turn == .zero)
    }
    #expect(QuarterTurn.zero.turned(.counterclockwise) == .counterclockwise90)
    #expect(QuarterTurn.zero.turned(.clockwise) == .counterclockwise270)
    for turn in QuarterTurn.allCases {
      #expect(turn.turned(.counterclockwise).turned(.clockwise) == turn)
    }
  }

  // MARK: - The crop panel

  @Test func `The panel follows the lock the canvas reports: a turn, a reset and an unlock`() throws {
    let (host, model, _) = try makeEditor()
    model.enterCrop(in: host.binding)

    // The canvas loads the whole image, which is portrait: Freeform takes
    // its orientation, so a ratio picked keeps it.
    model.cropGuideDidChange(Self.guide(Fixtures.wholeImageCrop, lock: nil))
    #expect(model.crop.aspectRatio.orientation == .portrait)
    model.selectAspectRatio(.ratio(.sixteenByNine))
    #expect(model.lockedAspectRatio == Self.sixteenByNine.swapped())

    // A turn turns the lock: the choice stays, in the other orientation.
    let turned = CropFeature(topLeftRect: CGRect(x: 0, y: 6, width: 18, height: 32), imageSize: Self.imageSize, quarterTurn: .counterclockwise90)
    model.cropGuideDidChange(Self.guide(turned, lock: Self.sixteenByNine))
    #expect(model.crop.aspectRatio == .init(choice: .ratio(.sixteenByNine), orientation: .landscape))
    #expect(model.lockedAspectRatio == Self.sixteenByNine)

    // A reset unlocks: Freeform, in the reset crop's orientation.
    model.cropGuideDidChange(Self.guide(Fixtures.wholeImageCrop, lock: nil))
    #expect(model.crop.aspectRatio == .init(choice: .freeform, orientation: .portrait))

    // Original stays Original when the canvas turns the image's ratio.
    model.selectAspectRatio(.original)
    #expect(model.lockedAspectRatio == Self.original)
    model.cropGuideDidChange(Self.guide(Fixtures.wholeImageCrop, lock: Self.original.swapped()))
    #expect(model.crop.aspectRatio == .init(choice: .original, orientation: .landscape))

    // A crop the canvas loads without the ratio unlocks it.
    model.cropGuideDidChange(Self.guide(Self.partialCrop, lock: nil))
    #expect(model.crop.aspectRatio.choice == .freeform)
    #expect(model.crop.aspectRatio.orientation == .landscape, "The partial crop is landscape.")

    // Outside crop mode the canvas only holds the lock it is given.
    model.selectAspectRatio(.square)
    model.leaveCrop()
    model.cropGuideDidChange(Self.guide(Self.partialCrop, lock: nil))
    #expect(model.crop.aspectRatio.choice == .square)
    #expect(host.writes == 0)
  }

  @Test func `Reset Crop asks the canvas in crop mode, and is enabled by a changed crop or a lock`() throws {
    let (host, model, canvas) = try makeEditor()
    model.resetCrop()
    #expect(canvas.commands.isEmpty, "Outside crop mode there is no crop panel.")
    #expect(model.canResetCrop(in: host.document) == false)

    model.enterCrop(in: host.binding)
    model.selectAspectRatio(.square)
    #expect(model.canResetCrop(in: host.document))
    model.resetCrop()
    #expect(canvas.commands == [.resetCrop])
    #expect(host.writes == 0, "The canvas writes the reset crop.")

    var cropped = Fixtures.plain
    cropped.crop = Self.partialCrop
    let (croppedHost, croppedModel, _) = try makeEditor(cropped)
    #expect(croppedModel.canResetCrop(in: croppedHost.document))
  }

  @Test func `Image > Reset Crop is enabled as the crop panel's button is, and resets through the canvas`() throws {
    let (host, model, canvas) = try makeEditor()
    let actions = PhotoEditorCommands.Editor.Actions(model: model, document: host.binding)
    func editor(isLoaded: Bool = true) -> PhotoEditorCommands.Editor {
      .init(actions: actions, document: host.document, isLoaded: isLoaded, hasFilters: true)
    }

    // A locked ratio kept after crop mode: outside it there is no panel.
    model.enterCrop(in: host.binding)
    model.selectAspectRatio(.square)
    model.leaveCrop()
    #expect(model.canResetCrop(in: host.document))
    #expect(editor().canResetCrop == false)

    model.enterCrop(in: host.binding)
    #expect(editor().canResetCrop)
    #expect(editor(isLoaded: false).canResetCrop == false)
    actions.resetCrop()
    #expect(canvas.commands == [.resetCrop])
    #expect(host.writes == 0, "The canvas writes the reset crop.")

    // The canvas reports the reset guide, unlocked: nothing is left to reset.
    model.cropGuideDidChange(Self.guide(Fixtures.wholeImageCrop, lock: nil))
    #expect(editor().canResetCrop == false)
  }

  // MARK: - Straighten

  @Test func `Straighten previews each angle, ends once, and levels within half a degree`() throws {
    let (host, model, _) = try makeEditor()
    model.enterCrop(in: host.binding)

    model.previewStraightenAngle(3.4)
    #expect(model.crop == .init(straightenAngle: .degrees(3.4), isStraightening: true))
    model.previewStraightenAngle(0.4)
    #expect(model.crop.straightenAngle == .zero)
    model.previewStraightenAngle(-0.5)
    #expect(model.crop.straightenAngle == .degrees(-0.5))
    model.previewStraightenAngle(60)
    #expect(model.crop.straightenAngle == .degrees(45), "The slider's range ends at 45 degrees.")

    model.endStraightening(at: 7.5)
    #expect(model.crop == .init(straightenAngle: .degrees(7.5), isStraightening: false))

    // A deferred end ends at the angle shown.
    model.previewStraightenAngle(-2)
    model.endStraightening()
    #expect(model.crop == .init(straightenAngle: .degrees(-2), isStraightening: false))
    #expect(host.writes == 0, "The canvas records and writes the crop.")
  }

  @Test func `The straighten angle follows the canvas's while the slider is in no operation`() throws {
    let (host, model, _) = try makeEditor()
    #expect(model.crop.straightenAngle == nil, "Until the canvas reports, its angle is left as it is.")
    let straightened = CropFeature(topLeftRect: CGRect(x: 4, y: 8, width: 12, height: 24), imageSize: Self.imageSize, straightenRadians: 0.1)

    // The canvas reports the document's crop outside crop mode too.
    model.cropGuideDidChange(Self.guide(straightened, lock: nil))
    #expect(model.crop.straightenAngle == .radians(0.1))

    model.enterCrop(in: host.binding)
    model.previewStraightenAngle(2)
    model.cropGuideDidChange(Self.guide(Fixtures.wholeImageCrop, lock: nil))
    #expect(model.crop.straightenAngle == .degrees(2), "The slider owns the angle during its operation.")
    model.endStraightening(at: 2)
    model.cropGuideDidChange(Self.guide(Fixtures.wholeImageCrop, lock: nil))
    #expect(model.crop.straightenAngle == .zero)
  }

  enum StraightenInterruption: CaseIterable, Sendable {
    case rotation
    case aspectRatio
    case orientation
    case resetCrop
    case revert
    case windowUndo
    case undoKey
    case leavingCrop
  }

  @Test(arguments: StraightenInterruption.allCases)
  func `An action during a straighten operation ends it, and the slider changes nothing more until it ends it`(
    _ interruption: StraightenInterruption
  ) throws {
    var opened = Fixtures.plain
    opened.effects.exposure = ExposureFeature(ev: 0.5)
    let (host, model, _) = try makeEditor(opened)
    model.enterCrop(in: host.binding)
    model.selectAspectRatio(.ratio(.threeByTwo))
    // An arrow key held on Straighten.
    model.previewStraightenAngle(5)

    switch interruption {
    case .rotation:
      model.rotate(.clockwise, in: host.binding)
    case .aspectRatio:
      model.selectAspectRatio(.square)
    case .orientation:
      model.setAspectRatioOrientation(model.crop.aspectRatio.orientation.turned)
    case .resetCrop:
      model.resetCrop()
    case .revert:
      model.revertToOriginal(in: host.binding)
    case .windowUndo:
      host.document.feature.effects.exposure = nil
      host.update(model)
    case .undoKey:
      // Command-Z, before the window's undo runs.
      model.applyPendingCrop()
    case .leavingCrop:
      model.leaveCrop()
    }
    #expect(model.crop.isStraightening == false)
    #expect(model.crop.straightenAngle == .degrees(5), "The canvas ends the edit at the angle it shows.")

    // The held key's later repeats, then its key-up.
    model.previewStraightenAngle(8)
    #expect(model.crop.straightenAngle == .degrees(5))
    #expect(model.crop.isStraightening == false)
    model.endStraightening(at: 9)
    #expect(model.crop.straightenAngle == .degrees(5))

    // The next press is an operation of its own.
    model.previewStraightenAngle(4)
    #expect(model.crop == .init(aspectRatio: model.crop.aspectRatio, straightenAngle: .degrees(4), isStraightening: true))
  }

  // MARK: - What crop mode turns off

  @Test func `Crop mode turns off Show Original, the zoom controls, the histogram, the filter strip and the gray point, and keeps their state for afterwards`() throws {
    let (host, model, canvas) = try makeEditor()
    let zoom = ImageEditorCanvas.Zoom(scale: 2, fitScale: 1, maximumScale: 8, displayScale: 2)
    model.canvasDidReportZoom(zoom)
    func editor() -> PhotoEditorCommands.Editor {
      .init(actions: .init(model: model, document: host.binding), document: host.document, isLoaded: true, hasFilters: true)
    }
    #expect(editor().canZoomIn && editor().canZoomOut && editor().canShowOriginal)

    model.enterCrop(in: host.binding)
    #expect(model.canShowOriginal(isLoaded: true) == false)
    model.setComparing(true)
    model.setHoldingOriginal(true)
    #expect(model.showsOriginal == false)
    #expect(model.viewerZoom == nil)
    #expect(model.zoom == zoom, "The canvas's last zoom stays for afterwards.")
    #expect(model.showsHistogram == false)
    #expect(model.isHistogramVisible)
    #expect(model.showsFilterStrip == false)
    #expect(model.isFilterStripVisible)
    #expect(model.canSampleGrayPoint(isLoaded: true) == false)
    model.beginGrayPointSampling()
    #expect(model.grayPointSampling == .off)

    // The menu bar's items, as the editor publishes them.
    let cropping = editor()
    #expect(cropping.isCropping)
    #expect(cropping.canCrop)
    #expect(cropping.canRotate)
    #expect(cropping.canZoomIn == false)
    #expect(cropping.canZoomOut == false)
    #expect(cropping.canShowOriginal == false)
    #expect(cropping.isHistogramVisible == false)
    #expect(cropping.canToggleHistogram == false)
    #expect(cropping.isFilterStripVisible == false)
    #expect(cropping.canToggleFilterStrip == false)
    #expect(cropping.canSampleGrayPoint == false)
    #expect(PhotoEditorCommands.histogramItemTitle(isVisible: cropping.isHistogramVisible) == "Show Histogram")

    model.leaveCrop()
    #expect(model.viewerZoom == zoom)
    #expect(model.showsHistogram)
    #expect(model.showsFilterStrip)
    #expect(model.canShowOriginal(isLoaded: true))
    let adjusting = editor()
    #expect(adjusting.isCropping == false)
    #expect(adjusting.canZoomIn && adjusting.canZoomOut && adjusting.canToggleHistogram && adjusting.canToggleFilterStrip)
    #expect(adjusting.canSampleGrayPoint)
    #expect(canvas.commands.isEmpty)
    #expect(host.writes == 0)
  }

  @Test func `Crop and the rotations are enabled once the image has loaded`() throws {
    let (host, model, _) = try makeEditor()
    let actions = PhotoEditorCommands.Editor.Actions(model: model, document: host.binding)
    let loading = PhotoEditorCommands.Editor(actions: actions, document: host.document, isLoaded: false, hasFilters: true)
    #expect(loading.canCrop == false)
    #expect(loading.canRotate == false)
    #expect(loading.isCropping == false)

    actions.setCropping(true)
    let loaded = PhotoEditorCommands.Editor(actions: actions, document: host.document, isLoaded: true, hasFilters: true)
    #expect(loaded.canCrop)
    #expect(loaded.canRotate)
    #expect(loaded.isCropping)
    #expect(loaded.canRevert == false)
  }
}

/// The crop panel's aspect ratio on its own: the ratio each choice locks,
/// and how it follows the lock and the output the canvas reports.
struct AspectRatioSelectionTests {

  private typealias Selection = AspectRatioSelection

  private static let landscapePhoto = AspectRatio(width: 3000, height: 2000)
  private static let portraitPhoto = AspectRatio(width: 2000, height: 3000)

  @Test func `Each choice locks its ratio in the orientation, and Original the photo's own`() {
    let ratios: [(Selection.Choice, AspectRatio?)] = [
      (.freeform, nil),
      (.original, Self.landscapePhoto),
      (.square, .square),
      (.ratio(.sixteenByNine), AspectRatio(width: 16, height: 9)),
      (.ratio(.tenByEight), AspectRatio(width: 5, height: 4)),
      (.ratio(.sevenByFive), AspectRatio(width: 7, height: 5)),
      (.ratio(.fourByThree), AspectRatio(width: 4, height: 3)),
      (.ratio(.fiveByThree), AspectRatio(width: 5, height: 3)),
      (.ratio(.threeByTwo), AspectRatio(width: 3, height: 2)),
    ]
    #expect(ratios.map(\.0) == Selection.Choice.allCases)
    for (choice, landscape) in ratios {
      for original in [Self.landscapePhoto, Self.portraitPhoto] {
        let landscapeLock = Selection(choice: choice, orientation: .landscape).lockedAspectRatio(original: original)
        let portraitLock = Selection(choice: choice, orientation: .portrait).lockedAspectRatio(original: original)
        #expect(landscapeLock == landscape)
        #expect(portraitLock == landscape.map { $0.height > $0.width ? $0 : $0.swapped() })
      }
    }
  }

  @Test func `Following a lock keeps the choice through a turn, selects the choice a lock is, and Freeform for none`() {
    var selection = Selection(choice: .original, orientation: .landscape)
    selection.follow(Self.landscapePhoto.swapped(), original: Self.landscapePhoto)
    #expect(selection == .init(choice: .original, orientation: .portrait))

    // 3:2 is the photo's ratio too, but the selection keeps Original; and
    // 3:2 stays 3:2 through a turn, though Original comes first.
    selection.follow(AspectRatio(width: 3, height: 2), original: Self.landscapePhoto)
    #expect(selection == .init(choice: .original, orientation: .landscape))
    var threeByTwo = Selection(choice: .ratio(.threeByTwo), orientation: .landscape)
    threeByTwo.follow(AspectRatio(width: 2, height: 3), original: Self.landscapePhoto)
    #expect(threeByTwo == .init(choice: .ratio(.threeByTwo), orientation: .portrait))

    selection.follow(AspectRatio(width: 8, height: 10), original: Self.landscapePhoto)
    #expect(selection == .init(choice: .ratio(.tenByEight), orientation: .portrait))

    selection.follow(nil, original: Self.landscapePhoto)
    #expect(selection == .init(choice: .freeform, orientation: .portrait))

    // A lock that is no choice's is not reported; it would select Freeform.
    selection = .init(choice: .ratio(.fourByThree), orientation: .landscape)
    selection.follow(AspectRatio(width: 21, height: 9), original: Self.landscapePhoto)
    #expect(selection.choice == .freeform)

    // The lock the selection already locks changes nothing.
    selection = .init(choice: .square, orientation: .portrait)
    selection.follow(.square, original: Self.landscapePhoto)
    #expect(selection == .init(choice: .square, orientation: .portrait))
  }

  @Test func `The menu names the iOS editor's ratios by their terms in the orientation`() {
    #expect(Selection.Choice.allCases.map { $0.title(in: .landscape) } == ["Freeform", "Original", "Square", "16:9", "10:8", "7:5", "4:3", "5:3", "3:2"])
    #expect(Selection.Choice.allCases.map { $0.title(in: .portrait) } == ["Freeform", "Original", "Square", "9:16", "8:10", "5:7", "3:4", "3:5", "2:3"])
  }

  @Test func `A choice without an orientation takes the output's, and a turn turns the orientation`() {
    for choice in [Selection.Choice.freeform, .square] {
      var selection = Selection(choice: choice, orientation: .landscape)
      selection.followOutput(size: CGSize(width: 100, height: 300))
      #expect(selection.orientation == .portrait)
      selection.followOutput(size: CGSize(width: 300, height: 300))
      #expect(selection.orientation == .landscape)
    }

    var locked = Selection(choice: .ratio(.threeByTwo), orientation: .landscape)
    locked.followOutput(size: CGSize(width: 100, height: 300))
    #expect(locked.orientation == .landscape, "A locked ratio keeps its orientation.")
    locked.turn()
    #expect(locked.orientation == .portrait)
    locked.turn()
    #expect(locked.orientation == .landscape)
  }
}
