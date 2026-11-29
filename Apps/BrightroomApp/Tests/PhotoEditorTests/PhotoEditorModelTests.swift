import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import Metal
import SwiftUI
import Testing

@testable import PhotoEditor

/// The editor model without a window: what it writes to the window's binding
/// and when, its section switches, Reset, Revert, Show Original, its zoom
/// commands, how it schedules the output analysis, and when it applies a gray
/// point.
@MainActor
struct PhotoEditorModelTests {

  private typealias Section = AdjustmentSection
  private typealias Change = AdjustmentChange
  typealias AnalysisRequest = PhotoEditorModel.AnalysisRequest
  typealias AnalysisResult = PhotoEditorModel.AnalysisResult
  typealias GrayPointRequest = PhotoEditorModel.GrayPointRequest

  /// A window-side document that counts writes, as a window that registers an
  /// undo action per write counts them.
  @MainActor
  final class Host {
    var document: ImageEditorDocument
    private(set) var writes = 0
    /// The document as the editor's `.onChange(of:)` last saw it.
    private var reported: ImageEditorDocument

    init(_ document: ImageEditorDocument) {
      self.document = document
      self.reported = document
    }

    var binding: Binding<ImageEditorDocument> {
      Binding(get: { self.document }, set: { self.document = $0; self.writes += 1 })
    }

    /// Reports the document's change since the last report, as the editor's
    /// `.onChange(of:)` does on its next update.
    func update(_ model: PhotoEditorModel) {
      guard document != reported else {
        return
      }
      model.documentDidChange(from: reported, to: document)
      reported = document
    }
  }

  /// An analysis that records each request and holds it until the test
  /// answers it.
  @MainActor
  final class Analyzer {
    private(set) var requests: [AnalysisRequest] = []
    private var waiting: [CheckedContinuation<AnalysisResult?, Never>] = []

    /// The analyses started and not answered yet.
    var inFlight: Int {
      waiting.count
    }

    func analyze(_ request: AnalysisRequest) async -> AnalysisResult? {
      requests.append(request)
      return await withCheckedContinuation { waiting.append($0) }
    }

    /// Answers the oldest analysis in flight.
    func answer(_ analysis: AnalysisResult?) {
      waiting.removeFirst().resume(returning: analysis)
    }

    /// Answers every analysis in flight.
    func answerAll(_ analysis: AnalysisResult?) {
      while waiting.isEmpty == false {
        answer(analysis)
      }
    }
  }

  /// A gray-point solve that records each request and holds it until the
  /// test answers it.
  @MainActor
  final class GrayPointSolver {
    private(set) var requests: [GrayPointRequest] = []
    private var waiting: [CheckedContinuation<Result<WhiteBalanceFeature?, GrayPoint.Rejection>, Never>] = []

    func solve(_ request: GrayPointRequest) async -> Result<WhiteBalanceFeature?, GrayPoint.Rejection> {
      requests.append(request)
      return await withCheckedContinuation { waiting.append($0) }
    }

    /// Answers the oldest solve in flight.
    func answer(_ result: Result<WhiteBalanceFeature?, GrayPoint.Rejection>) {
      waiting.removeFirst().resume(returning: result)
    }

    /// Answers every solve in flight.
    func answerAll(_ result: Result<WhiteBalanceFeature?, GrayPoint.Rejection>) {
      while waiting.isEmpty == false {
        answer(result)
      }
    }
  }

  /// Actions that first write the live value of another control.
  enum Action: CaseIterable, Sendable {
    case otherControl
    case sectionSwitch
    case reset
    case revert
    case preset
    case grayPoint
  }

  /// Events that drop the live value without writing it.
  enum Drop: CaseIterable, Sendable {
    case outsideChange
    case disappearance
  }

  /// Events that end a control's operation before the control ends it, such
  /// as while its arrow key is still held.
  enum Interruption: CaseIterable, Sendable {
    case otherControl
    case sectionSwitch
    case revert
    case preset
    case windowUndo
  }

  /// Events during a gray point's solve that make its result stale.
  enum GrayPointInterruption: CaseIterable, Sendable {
    case preview
    case commit
    case outsideChange
    /// An outside change the editor's `.onChange(of:)` has not reported yet.
    case unreportedOutsideChange
    case anotherImage
    case revert
    case disappearance
  }

  private static let imageSize = Fixtures.rotatedJPEGSize

  /// A feature without values, over the whole image.
  private static var plain: ImageEditorFeature {
    Fixtures.plain
  }

  /// `plain` with `changes` applied in order.
  private static func feature(_ changes: Change...) -> ImageEditorFeature {
    var feature = plain
    for change in changes {
      change.apply(to: &feature)
    }
    return feature
  }

  private static let preset = FilterFeature(
    name: "Warm",
    id: "warm",
    effects: [AnyImageEffect(BrightnessFeature(value: 0.1))]
  )

  private static var localBlur: LocalAdjustmentFeature<GaussianBlurFeature> {
    let stroke = BrushMask.Stroke(
      stampCenters: [CGPoint(x: 10, y: 20)],
      brush: .init(diameter: 8, hardness: 1, opacity: 1)
    )
    return LocalAdjustmentFeature(mask: .brush(BrushMask(strokes: [stroke]))) {
      GaussianBlurFeature(radius: .absolute(4))
    }
  }

  /// A feature that sets every member, over part of the image.
  private static var full: ImageEditorFeature {
    ImageEditorFeature(
      effects: .init(
        preset: preset,
        exposure: ExposureFeature(ev: 0.5),
        brightness: BrightnessFeature(value: 0.1),
        whiteBalance: WhiteBalanceFeature(temperature: 600, tint: -20),
        dehaze: DehazeFeature(amount: 35),
        highlights: HighlightsFeature(value: 0.3),
        shadows: ShadowsFeature(value: -0.2),
        vibrance: VibranceFeature(amount: 45),
        saturation: SaturationFeature(value: 0.5),
        contrast: ContrastFeature(value: 0.1),
        whites: WhitesFeature(amount: -10),
        blacks: BlacksFeature(amount: -30),
        colorGrading: ColorGradingFeature(midtones: .init(hue: 200, saturation: 40)),
        clarity: ClarityFeature(amount: 25),
        texture: TextureFeature(amount: -15),
        sharpen: SharpenFeature(intensity: 0.4, radius: .absolute(2)),
        unsharpMask: UnsharpMaskFeature(intensity: 0.5, radius: .absolute(3)),
        gaussianBlur: GaussianBlurFeature(radius: .proportional(10)),
        fade: FadeFeature(intensity: 0.2),
        grain: GrainFeature.CameraRaw(amount: 20, size: 40, roughness: 60, seed: 7),
        custom: [AnyImageEffect(ExposureFeature(ev: 1))]
      ),
      localBlur: localBlur,
      crop: CropFeature(rect: CGRect(x: 2, y: 4, width: 16, height: 30)),
      vignette: VignetteFeature(value: 0.5)
    )
  }

  /// A host of a document of `feature`, and the model of an editor that opens
  /// it.
  private func makeEditor(
    _ feature: ImageEditorFeature = Self.plain,
    analyze: @escaping @Sendable (AnalysisRequest) async -> AnalysisResult? = { _ in nil },
    solveGrayPoint: @escaping @Sendable (GrayPointRequest) async -> Result<WhiteBalanceFeature?, GrayPoint.Rejection> = {
      _ in .success(nil)
    }
  ) throws -> (host: Host, model: PhotoEditorModel) {
    let host = Host(try Fixtures.makeDocument(feature: feature))
    let model = PhotoEditorModel(
      documentAtStart: host.document,
      analyze: analyze,
      solveGrayPoint: solveGrayPoint
    )
    return (host, model)
  }

  /// Waits until `condition` holds, for at most five seconds.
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

  // MARK: - Operations

  @Test func `A drag shows its values live and is written once at its end`() throws {
    let (host, model) = try makeEditor()
    for value in stride(from: 10.0, through: 50, by: 10) {
      model.preview(.slider(.exposure, value), in: host.binding)
    }
    #expect(host.writes == 0)
    #expect(host.document.feature == Self.plain)
    #expect(model.displayedFeature(of: host.document) == Self.feature(.slider(.exposure, 50)))

    model.commit(.slider(.exposure, 60), to: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature == Self.feature(.slider(.exposure, 60)))
    #expect(model.displayedFeature(of: host.document) == host.document.feature)
  }

  @Test func `Each completed operation is a step of its own`() throws {
    let (host, model) = try makeEditor()
    model.commit(.slider(.exposure, 40), to: host.binding)
    model.commit(.slider(.contrast, 30), to: host.binding)
    #expect(host.writes == 2)

    var undone = host.document
    undone.undo()
    #expect(undone.feature == Self.feature(.slider(.exposure, 40)))
    undone.undo()
    #expect(undone.feature == Self.plain)
  }

  @Test func `An operation that leaves the feature as it is writes nothing`() throws {
    let (host, model) = try makeEditor(Self.feature(.slider(.saturation, 50)))
    model.commit(.slider(.saturation, 50), to: host.binding)
    // A drag that returns to where it started.
    model.preview(.slider(.saturation, 80), in: host.binding)
    model.commit(.slider(.saturation, 50), to: host.binding)
    #expect(host.writes == 0)
  }

  @Test(arguments: Action.allCases)
  func `A live value is written as its own step before any other action`(_ action: Action) async throws {
    // Saturation gives the switch, Reset and Revert something to remove.
    let opened = Self.feature(.slider(.saturation, 50))
    let (host, model) = try makeEditor(
      opened,
      solveGrayPoint: { _ in .success(WhiteBalanceFeature(temperature: 500)) }
    )
    model.preview(.slider(.exposure, 40), in: host.binding)
    let live = model.displayedFeature(of: host.document)

    switch action {
    case .otherControl:
      model.preview(.slider(.contrast, 30), in: host.binding)
      #expect(host.writes == 1, "The other control's first value writes the live value.")
      model.commit(.slider(.contrast, 30), to: host.binding)
    case .sectionSwitch:
      model.setSection(.color, isOn: false, in: host.binding)
    case .reset:
      model.resetAdjustments(in: host.binding)
    case .revert:
      model.revertToOriginal(in: host.binding)
    case .preset:
      model.selectPreset(Self.preset, in: host.binding)
    case .grayPoint:
      let previewSource = try await Fixtures.previewSource(of: host.document.source)
      model.beginGrayPointSampling()
      model.sampleGrayPoint(atOutputPoint: CGPoint(x: 10, y: 20), previewSource: previewSource, in: host.binding)
      #expect(host.writes == 1, "The click writes the live value.")
      await model.grayPointTask?.value
    }

    #expect(host.writes == 2)
    #expect(host.document.feature != live)
    var undone = host.document
    undone.undo()
    #expect(undone.feature == live, "Undo returns to the live value, written as a step of its own.")
    undone.undo()
    #expect(undone.feature == opened)
  }

  @Test func `Ending an operation writes only while that operation is live`() throws {
    let (host, model) = try makeEditor()
    model.preview(.slider(.exposure, 40), in: host.binding)
    model.endOperation(.slider(.contrast), in: host.binding)
    #expect(host.writes == 0, "Another control's end writes nothing.")

    model.endOperation(.slider(.exposure), in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature == Self.feature(.slider(.exposure, 40)))

    model.endOperation(.slider(.exposure), in: host.binding)
    #expect(host.writes == 1, "The operation is over.")
  }

  @Test(arguments: Drop.allCases)
  func `The late end of a dropped operation writes nothing`(_ drop: Drop) throws {
    let (host, model) = try makeEditor()
    model.preview(.slider(.exposure, 40), in: host.binding)

    switch drop {
    case .outsideChange:
      host.document.feature.effects.saturation = SaturationFeature(value: 0.5)
      host.update(model)
    case .disappearance:
      model.editorDidDisappear()
    }
    let document = host.document
    #expect(model.displayedFeature(of: document) == document.feature, "The live value is dropped.")

    model.endOperation(.slider(.exposure), in: host.binding)
    #expect(host.writes == 0)
    #expect(host.document == document)
  }

  @Test(arguments: Interruption.allCases)
  func `A control whose operation another action ended writes nothing more until it ends it`(
    _ interruption: Interruption
  ) throws {
    let (host, model) = try makeEditor()
    model.commit(.slider(.exposure, 20), to: host.binding)
    host.update(model)
    // An arrow key held on Exposure.
    model.preview(.slider(.exposure, 30), in: host.binding)

    switch interruption {
    case .otherControl:
      model.commit(.slider(.contrast, 30), to: host.binding)
    case .sectionSwitch:
      model.setSection(.light, isOn: false, in: host.binding)
    case .revert:
      model.revertToOriginal(in: host.binding)
    case .preset:
      model.selectPreset(Self.preset, in: host.binding)
    case .windowUndo:
      host.document.undo()
    }
    host.update(model)
    let document = host.document
    let writes = host.writes

    // The held key's later repeats, then its key-up.
    model.preview(.slider(.exposure, 31), in: host.binding)
    #expect(model.displayedFeature(of: host.document) == document.feature, "A later value shows nothing.")
    model.commit(.slider(.exposure, 32), to: host.binding)
    #expect(host.writes == writes)
    #expect(host.document == document)

    // The next press is an operation of its own.
    model.preview(.slider(.exposure, 10), in: host.binding)
    model.commit(.slider(.exposure, 10), to: host.binding)
    #expect(host.writes == writes + 1)
    #expect(host.document.feature.effects.exposure == Self.feature(.slider(.exposure, 10)).effects.exposure)
  }

  @Test func `The late end of an operation the model ended clears it for the control's next operation`() throws {
    let (host, model) = try makeEditor()
    model.preview(.slider(.exposure, 40), in: host.binding)
    // Stepped back to the document's value: nothing is live, yet the
    // operation goes on.
    model.preview(.slider(.exposure, 0), in: host.binding)
    model.revertToOriginal(in: host.binding)
    model.preview(.slider(.exposure, 10), in: host.binding)
    #expect(model.displayedFeature(of: host.document) == host.document.feature)

    // Focus left during the key step.
    model.endOperation(.slider(.exposure), in: host.binding)
    #expect(host.writes == 0)

    model.commit(.slider(.exposure, 10), to: host.binding)
    #expect(host.writes == 1)
  }

  @Test func `After the editor leaves the screen and comes back, a control's operation writes`() throws {
    let (host, model) = try makeEditor()
    model.preview(.slider(.exposure, 40), in: host.binding)
    model.editorDidDisappear()

    model.preview(.slider(.exposure, 10), in: host.binding)
    #expect(model.displayedFeature(of: host.document) == Self.feature(.slider(.exposure, 10)))
    model.commit(.slider(.exposure, 10), to: host.binding)
    #expect(host.writes == 1)
  }

  @Test func `The write a preview makes first does not drop the live value it then sets`() throws {
    let (host, model) = try makeEditor()
    model.preview(.slider(.exposure, 40), in: host.binding)
    model.preview(.slider(.contrast, 30), in: host.binding)
    #expect(host.writes == 1)

    // The editor's `.onChange(of:)` sees its own write on the next update.
    host.update(model)
    let expected = Self.feature(.slider(.exposure, 40), .slider(.contrast, 30))
    #expect(model.displayedFeature(of: host.document) == expected)

    model.endOperation(.slider(.contrast), in: host.binding)
    #expect(host.writes == 2)
    #expect(host.document.feature == expected)
  }

  @Test func `An outside change of the feature drops the live value`() throws {
    let (host, model) = try makeEditor()
    model.commit(.slider(.exposure, 40), to: host.binding)
    host.update(model)
    model.preview(.slider(.contrast, 30), in: host.binding)

    // The window undoes the exposure.
    host.document.undo()
    host.update(model)
    #expect(host.document.feature == Self.plain)
    #expect(model.displayedFeature(of: host.document) == Self.plain, "The document wins.")

    model.endOperation(.slider(.contrast), in: host.binding)
    #expect(host.writes == 1)
  }

  @Test func `A redo by the window back to the editor's last write drops the live value`() throws {
    let (host, model) = try makeEditor()
    model.commit(.slider(.exposure, 40), to: host.binding)
    host.update(model)
    let written = host.document.feature

    // A wheel drag goes on while the window undoes and redoes.
    let grading = Change.colorGrading(ColorGradingFeature(midtones: .init(hue: 200, saturation: 40)))
    model.preview(grading, in: host.binding)
    host.document.undo()
    host.update(model)
    model.preview(grading, in: host.binding)
    host.document.redo()
    host.update(model)
    #expect(host.document.feature == written)
    #expect(model.displayedFeature(of: host.document) == written, "The document wins.")

    model.endOperation(.colorGrading, in: host.binding)
    #expect(host.writes == 1)
  }

  @Test func `A document of another image is never written and never followed`() throws {
    let opened = Self.feature(.slider(.exposure, 40))
    let (host, model) = try makeEditor(opened)
    // The window binds a document of another image, without a new identity.
    let other = Host(try Fixtures.makeDocument(feature: opened))
    #expect(other.document.source != model.source)

    model.preview(.slider(.contrast, 30), in: other.binding)
    #expect(model.displayedFeature(of: host.document) == opened, "Nothing of the other image is shown.")
    model.commit(.slider(.contrast, 30), to: other.binding)
    model.setSection(.light, isOn: false, in: other.binding)
    model.resetSection(.light, in: other.binding)
    model.resetAdjustments(in: other.binding)
    model.revertToOriginal(in: other.binding)
    model.selectPreset(Self.preset, in: other.binding)
    var changed = other.document
    changed.feature.effects.saturation = SaturationFeature(value: 0.5)
    model.canvasBinding(for: other.binding).wrappedValue = changed
    #expect(other.writes == 0)
    #expect(other.document.feature == opened)

    // A change to such a document follows nothing: the kept values and the
    // live value stay.
    model.setSection(.light, isOn: false, in: host.binding)
    model.preview(.slider(.saturation, 50), in: host.binding)
    model.documentDidChange(from: host.document, to: other.document)
    #expect(model.switchState(of: .light, in: host.document) == .off)
    #expect(model.displayedFeature(of: host.document) == Self.feature(.slider(.saturation, 50)))
  }

  /// The macOS canvas only views the image today, but the binding it gets
  /// writes through the same rules as the controls.
  @Test func `A canvas change is a write of its own and leaves the live value to its control`() throws {
    let (host, model) = try makeEditor()
    model.preview(.slider(.exposure, 40), in: host.binding)
    let live = model.displayedFeature(of: host.document)

    var changed = host.document
    changed.feature.vignette = VignetteFeature(value: 0.5)
    model.canvasBinding(for: host.binding).wrappedValue = changed
    host.update(model)
    #expect(host.writes == 1)
    #expect(host.document.feature == changed.feature, "The live value is not written with it.")
    #expect(model.displayedFeature(of: host.document) == live, "The control's value stays live.")

    model.canvasBinding(for: host.binding).wrappedValue = host.document
    #expect(host.writes == 1, "A canvas change that changes nothing is not written.")
  }

  // MARK: - Section switches

  @Test func `Switching a section off and on writes once each and restores its values`() throws {
    let opened = Self.feature(.slider(.exposure, 40), .slider(.contrast, 30), .slider(.saturation, 50))
    let (host, model) = try makeEditor(opened)
    #expect(model.switchState(of: .light, in: host.document) == .on)

    model.setSection(.light, isOn: false, in: host.binding)
    host.update(model)
    #expect(host.writes == 1)
    #expect(host.document.feature == Self.feature(.slider(.saturation, 50)))
    #expect(model.switchState(of: .light, in: host.document) == .off)
    #expect(
      Section.light.members(of: model.shownEdit(for: .light, in: host.document)) == Section.light.members(of: PhotoEdit(feature: opened)),
      "The rows show the kept values."
    )

    // Collapsed, so that switching on expands it.
    model.toggleExpansion(of: .light)
    #expect(model.expandedSections.contains(.light) == false)
    model.setSection(.light, isOn: true, in: host.binding)
    host.update(model)
    #expect(host.writes == 2)
    #expect(host.document.feature == opened)
    #expect(model.switchState(of: .light, in: host.document) == .on)
    #expect(model.switches.isEmpty)
    #expect(model.expandedSections.contains(.light))

    model.setSection(.light, isOn: true, in: host.binding)
    #expect(host.writes == 2, "Nothing kept: nothing to write.")
  }

  @Test func `Editing a switched-off section restores it in the same write`() throws {
    let (host, model) = try makeEditor(Self.feature(.slider(.exposure, 40), .slider(.contrast, 30)))
    model.setSection(.light, isOn: false, in: host.binding)

    model.preview(.slider(.exposure, 60), in: host.binding)
    let expected = Self.feature(.slider(.exposure, 60), .slider(.contrast, 30))
    #expect(model.displayedFeature(of: host.document) == expected)
    #expect(model.switchState(of: .light, in: host.document) == .on, "The edit switches the card on.")

    model.commit(.slider(.exposure, 60), to: host.binding)
    #expect(host.writes == 2)
    #expect(host.document.feature == expected)
    #expect(model.switches.keptEdit(for: .light) == nil)
  }

  @Test func `Dragging a switched-off section's only value to neutral forgets its kept values`() throws {
    let (host, model) = try makeEditor(Self.feature(.slider(.saturation, 50)))
    model.setSection(.color, isOn: false, in: host.binding)
    #expect(model.switchState(of: .color, in: host.document) == .off)

    model.commit(.slider(.saturation, 0), to: host.binding)
    #expect(host.writes == 1, "The section stays without values, so nothing is written.")
    #expect(model.switchState(of: .color, in: host.document) == nil, "The switch goes with the kept values.")
  }

  @Test func `An undo of a switch-off by the window forgets the kept values`() throws {
    let opened = Self.feature(.slider(.exposure, 40))
    let (host, model) = try makeEditor(opened)
    model.setSection(.light, isOn: false, in: host.binding)
    host.update(model)
    #expect(model.switchState(of: .light, in: host.document) == .off)

    host.document.undo()
    host.update(model)
    #expect(host.document.feature == opened)
    #expect(model.switches.isEmpty)
    #expect(model.switchState(of: .light, in: host.document) == .on)
  }

  // MARK: - Reset

  @Test func `Reset removes every section's values, and brightness and the blur, in one step and keeps what no section owns`() throws {
    let opened = Self.full
    let (host, model) = try makeEditor(opened)
    #expect(model.canResetAdjustments(in: host.document))

    model.resetAdjustments(in: host.binding)
    #expect(host.writes == 1)
    let reset = host.document.feature
    #expect(reset == Section.clearingAll(in: opened))
    // No card shows them, as Lightroom has neither.
    #expect(reset.effects.brightness == nil)
    #expect(reset.effects.gaussianBlur == nil)
    #expect(reset.effects.preset == opened.effects.preset)
    #expect(reset.crop == opened.crop)
    #expect(reset.localBlur == opened.localBlur)
    #expect(reset.effects.custom == opened.effects.custom)
    #expect(reset.effects.sharpen == opened.effects.sharpen)
    #expect(reset.effects.unsharpMask == opened.effects.unsharpMask)
    #expect(reset.effects.fade == opened.effects.fade)
    #expect(Section.allCases.allSatisfy { $0.hasValues(in: reset) == false })
    #expect(model.canResetAdjustments(in: host.document) == false)

    var undone = host.document
    undone.undo()
    #expect(undone.feature == opened)
  }

  @Test func `Reset is enabled only with values or kept values`() throws {
    let (plainHost, plainModel) = try makeEditor()
    #expect(plainModel.canResetAdjustments(in: plainHost.document) == false)
    plainModel.preview(.slider(.exposure, 40), in: plainHost.binding)
    #expect(plainModel.canResetAdjustments(in: plainHost.document), "A live value counts.")

    let (host, model) = try makeEditor(Self.feature(.slider(.saturation, 50)))
    model.setSection(.color, isOn: false, in: host.binding)
    #expect(host.document.feature == Self.plain)
    #expect(model.canResetAdjustments(in: host.document), "Kept values count.")

    model.resetAdjustments(in: host.binding)
    #expect(host.writes == 1, "Only kept values: nothing to write.")
    #expect(model.switches.isEmpty)
    #expect(model.canResetAdjustments(in: host.document) == false)
  }

  /// No card shows brightness or the blur, which Lightroom has neither of,
  /// and Reset removes them, so either alone is something to reset, though
  /// no section has values.
  @Test func `Brightness or the blur alone is something to reset, and Reset removes it in one write`() throws {
    var brightness = Self.plain
    brightness.effects.brightness = BrightnessFeature(value: 0.1)
    var blur = Self.plain
    blur.effects.gaussianBlur = GaussianBlurFeature(radius: .proportional(10))

    for opened in [brightness, blur] {
      let (host, model) = try makeEditor(opened)
      #expect(model.canResetAdjustments(in: host.document))
      #expect(Section.allCases.allSatisfy { model.canReset($0, in: host.document) == false })
      #expect(model.canResetAnySection(in: host.document) == false, "Reset Section would open onto no item.")

      model.resetAdjustments(in: host.binding)
      #expect(host.writes == 1)
      #expect(host.document.feature == Self.plain)
      #expect(model.canResetAdjustments(in: host.document) == false)
    }
  }

  /// The Reset Section menus are enabled exactly while one of their items is.
  @Test func `Reset Section is enabled exactly while a section can be reset`() throws {
    let (plainHost, plainModel) = try makeEditor()
    #expect(plainModel.canResetAnySection(in: plainHost.document) == false)
    plainModel.preview(.slider(.exposure, 40), in: plainHost.binding)
    #expect(plainModel.canResetAnySection(in: plainHost.document), "A live value counts.")

    var brightness = Self.feature(.slider(.saturation, 50))
    brightness.effects.brightness = BrightnessFeature(value: 0.1)
    let (host, model) = try makeEditor(brightness)
    #expect(model.canResetAnySection(in: host.document))
    model.setSection(.color, isOn: false, in: host.binding)
    #expect(model.canResetAnySection(in: host.document), "Kept values count.")
    model.resetSection(.color, in: host.binding)
    #expect(model.canResetAnySection(in: host.document) == false, "Brightness alone belongs to no section.")
    #expect(model.canResetAdjustments(in: host.document))
  }

  @Test func `Resetting a section removes its values in one write, or only forgets kept ones`() throws {
    let (host, model) = try makeEditor(Self.feature(.slider(.exposure, 40), .slider(.saturation, 50)))
    #expect(model.canReset(.light, in: host.document))

    model.resetSection(.light, in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature == Self.feature(.slider(.saturation, 50)))
    #expect(model.canReset(.light, in: host.document) == false)

    model.setSection(.color, isOn: false, in: host.binding)
    #expect(host.writes == 2)
    #expect(model.canReset(.color, in: host.document))
    model.resetSection(.color, in: host.binding)
    #expect(host.writes == 2, "Only kept values: nothing to write.")
    #expect(model.switchState(of: .color, in: host.document) == nil)
  }

  /// The Color Grading group's Reset, in a switched-on card, removes the
  /// grading in one write and leaves the card's other values.
  @Test func `The Color Grading group's Reset removes the grading in one write`() throws {
    let saturation = Change.slider(.saturation, 50)
    let grading = Change.colorGrading(ColorGradingFeature(midtones: .init(hue: 200, saturation: 40)))
    let (host, model) = try makeEditor(Self.feature(saturation, grading))

    model.resetColorGrading(in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature == Self.feature(saturation))
    #expect(model.switchState(of: .color, in: host.document) == .on)

    var undone = host.document
    undone.undo()
    #expect(undone.feature == Self.feature(saturation, grading))
  }

  /// In a switched-off Color card the group's Reset forgets the kept grading
  /// and writes nothing, as a section's Reset does with only kept values: it
  /// never puts the card's white balance, Vibrance or Saturation back on the
  /// photo.
  @Test func `The Color Grading group's Reset in a switched-off card forgets the kept grading`() throws {
    let saturation = Change.slider(.saturation, 50)
    let grading = Change.colorGrading(ColorGradingFeature(midtones: .init(hue: 200, saturation: 40)))
    let (host, model) = try makeEditor(Self.feature(saturation, grading))
    model.setSection(.color, isOn: false, in: host.binding)
    #expect(host.writes == 1)

    model.resetColorGrading(in: host.binding)
    #expect(host.writes == 1, "Nothing on the photo to write.")
    #expect(host.document.feature == Self.plain)
    #expect(model.switchState(of: .color, in: host.document) == .off, "Saturation stays kept.")
    #expect(model.shownEdit(for: .color, in: host.document).feature == Self.feature(saturation))

    model.setSection(.color, isOn: true, in: host.binding)
    #expect(host.document.feature == Self.feature(saturation), "Switching on puts back what stayed kept.")

    // With only a grading kept, its switch goes.
    let (gradingHost, gradingModel) = try makeEditor(Self.feature(grading))
    gradingModel.setSection(.color, isOn: false, in: gradingHost.binding)
    gradingModel.resetColorGrading(in: gradingHost.binding)
    #expect(gradingHost.writes == 1)
    #expect(gradingModel.switchState(of: .color, in: gradingHost.document) == nil)
    #expect(gradingModel.switches.isEmpty)
  }

  /// Color's switch covers its white balance, Vibrance, Saturation and Color
  /// Grading, and Effects' its texture, clarity, haze, vignette and grain, as
  /// Light's covers its tone: each card's members, and nothing else.
  @Test(arguments: AdjustmentSection.allCases)
  func `Each card's switch and reset cover exactly its members`(_ section: AdjustmentSection) throws {
    let opened = Self.full
    var cleared = opened
    switch section {
    case .light:
      cleared.effects.exposure = nil
      cleared.effects.contrast = nil
      cleared.effects.highlights = nil
      cleared.effects.shadows = nil
      cleared.effects.whites = nil
      cleared.effects.blacks = nil
    case .color:
      cleared.effects.whiteBalance = nil
      cleared.effects.vibrance = nil
      cleared.effects.saturation = nil
      cleared.effects.colorGrading = nil
    case .effects:
      cleared.effects.texture = nil
      cleared.effects.clarity = nil
      cleared.effects.dehaze = nil
      cleared.vignette = nil
      cleared.effects.grain = nil
    }
    let (host, model) = try makeEditor(opened)

    model.setSection(section, isOn: false, in: host.binding)
    host.update(model)
    #expect(host.document.feature == cleared)
    for other in Section.allCases where other != section {
      #expect(model.switchState(of: other, in: host.document) == .on, "\(other)")
    }

    model.setSection(section, isOn: true, in: host.binding)
    host.update(model)
    #expect(host.document.feature == opened)

    model.resetSection(section, in: host.binding)
    #expect(host.document.feature == cleared)
    #expect(host.writes == 3)
  }

  // MARK: - Revert

  @Test func `Revert writes the original over the whole image with the custom effects, and forgets kept values`() throws {
    let opened = Self.full
    let (host, model) = try makeEditor(opened)
    model.setSection(.color, isOn: false, in: host.binding)
    let switchedOff = host.document.feature
    #expect(model.canRevert(host.document, isLoaded: true))

    model.revertToOriginal(in: host.binding)
    #expect(host.writes == 2)
    #expect(host.document.feature == ImageEditorFeature(effects: .init(custom: opened.effects.custom), crop: Fixtures.wholeImageCrop))
    #expect(model.switches.isEmpty)
    #expect(model.canRevert(host.document, isLoaded: true) == false)

    var undone = host.document
    undone.undo()
    #expect(undone.feature == switchedOff, "Revert is a step of its own.")
  }

  @Test func `Revert returns a turned and straightened crop to the whole image, level and unturned`() throws {
    var opened = Self.plain
    opened.crop = CropFeature(
      topLeftRect: CGRect(x: 2, y: 4, width: 12, height: 20),
      imageSize: Self.imageSize,
      quarterTurn: .counterclockwise90,
      straightenRadians: 0.1
    )
    let (host, model) = try makeEditor(opened)
    #expect(opened.hasAnyEffect == false)
    #expect(model.canRevert(host.document, isLoaded: true), "A crop alone is something to revert.")

    model.revertToOriginal(in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature == Self.plain)
    #expect(host.document.feature.crop.quarterTurn == .zero)
    #expect(host.document.feature.crop.straightenRadians == 0)
    #expect(model.canRevert(host.document, isLoaded: true) == false)

    var undone = host.document
    undone.undo()
    #expect(undone.feature == opened)
  }

  /// Revert writes no crop that the canvas draws the same as the one the
  /// document has.
  @Test func `A crop that selects the whole image, level and unturned, is nothing to revert, and Revert keeps it`() throws {
    // Edges past the image snap to the whole image.
    let crop = CropFeature(rect: CGRect(x: -0.25, y: -0.25, width: 20.5, height: 40.5))
    try #require(crop != Fixtures.wholeImageCrop)
    try #require(crop.isPixelEquivalent(to: Fixtures.wholeImageCrop, imageSize: Self.imageSize))
    var opened = Self.plain
    opened.crop = crop

    let (cropHost, cropModel) = try makeEditor(opened)
    #expect(cropModel.canRevert(cropHost.document, isLoaded: true) == false)
    cropModel.revertToOriginal(in: cropHost.binding)
    #expect(cropHost.writes == 0)

    opened.effects.exposure = ExposureFeature(ev: 0.5)
    let (host, model) = try makeEditor(opened)
    #expect(model.canRevert(host.document, isLoaded: true))
    model.revertToOriginal(in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature == ImageEditorFeature(crop: crop))
  }

  @Test func `Revert is enabled once the image has loaded and something differs`() throws {
    let (host, model) = try makeEditor(Self.feature(.slider(.exposure, 40)))
    #expect(model.canRevert(host.document, isLoaded: false) == false)
    #expect(model.canRevert(host.document, isLoaded: true))

    let (plainHost, plainModel) = try makeEditor()
    #expect(plainModel.canRevert(plainHost.document, isLoaded: true) == false)
    plainModel.preview(.slider(.exposure, 40), in: plainHost.binding)
    #expect(plainModel.canRevert(plainHost.document, isLoaded: true), "A live value counts.")

    var custom = Self.plain
    custom.effects.custom = [AnyImageEffect(ExposureFeature(ev: 1))]
    let (customHost, customModel) = try makeEditor(custom)
    #expect(customModel.canRevert(customHost.document, isLoaded: true) == false, "Revert keeps the custom effects.")
  }

  // MARK: - Show Original

  @Test func `Show Original shows the original in the current crop, writes nothing, and editing ends it`() throws {
    let crop = CropFeature(rect: CGRect(x: 0, y: 10, width: 20, height: 20))
    let custom = [AnyImageEffect(ExposureFeature(ev: 1))]
    var opened = Self.feature(.slider(.exposure, 40))
    opened.crop = crop
    opened.effects.custom = custom
    opened.effects.preset = Self.preset
    opened.localBlur = Self.localBlur
    opened.vignette = VignetteFeature(value: 0.5)
    let (host, model) = try makeEditor(opened)
    #expect(model.canvasFeature(of: host.document, previewSource: nil) == opened)

    model.setComparing(true)
    #expect(model.showsOriginal)
    #expect(model.canvasFeature(of: host.document, previewSource: nil) == ImageEditorFeature(effects: .init(custom: custom), crop: crop))
    #expect(model.displayedFeature(of: host.document) == opened, "The controls keep showing the edit.")
    model.setComparing(false)
    model.setHoldingOriginal(true)
    #expect(model.canvasFeature(of: host.document, previewSource: nil) == ImageEditorFeature(effects: .init(custom: custom), crop: crop))
    model.setHoldingOriginal(false)
    #expect(model.canvasFeature(of: host.document, previewSource: nil) == opened)
    #expect(host.writes == 0)

    model.setComparing(true)
    model.preview(.slider(.contrast, 30), in: host.binding)
    #expect(model.isComparing == false)
    #expect(model.showsOriginal == false)

    model.setHoldingOriginal(true)
    #expect(model.showsOriginal)
    model.commit(.slider(.contrast, 30), to: host.binding)
    #expect(model.isHoldingOriginal == false)
    #expect(host.writes == 1, "Only the edit writes.")

    model.setComparing(true)
    model.selectPreset(nil, in: host.binding)
    #expect(model.isComparing == false)
  }

  // MARK: - View state

  @Test func `The cards open by default and where the document has values, and the inspector follows its tool`() throws {
    let (_, plainModel) = try makeEditor()
    #expect(plainModel.expandedSections == [.light, .color])

    let (_, model) = try makeEditor(Self.feature(.slider(.clarity, 50)))
    #expect(model.expandedSections == [.light, .color, .effects])
    model.toggleExpansion(of: .light)
    #expect(model.expandedSections == [.color, .effects])

    #expect(model.selectedTool == .adjust)
    model.setInspectorPresented(false)
    #expect(model.selectedTool == nil)
    model.setInspectorPresented(true)
    #expect(model.selectedTool == .adjust)
  }

  @Test func `The Color Grading group opens where the document has a grading, and toggles on its own`() throws {
    let (_, plainModel) = try makeEditor()
    #expect(plainModel.isColorGradingExpanded == false)
    plainModel.toggleColorGradingExpansion()
    #expect(plainModel.isColorGradingExpanded)
    #expect(plainModel.expandedSections == [.light, .color], "The cards stay as they were.")

    let (_, model) = try makeEditor(Self.feature(.colorGrading(ColorGradingFeature(global: .init(hue: 30, saturation: 40)))))
    #expect(model.isColorGradingExpanded)
    model.toggleExpansion(of: .color)
    #expect(model.isColorGradingExpanded, "Collapsing the card leaves the group as it was.")
    model.toggleColorGradingExpansion()
    #expect(model.isColorGradingExpanded == false)
  }

  /// Switching a section on expands its card so it shows the values it puts
  /// back; switching Color on also expands the Color Grading group when it
  /// puts a grading back.
  @Test func `Switching Color on with a kept grading expands the Color Grading group`() throws {
    let grading = Change.colorGrading(ColorGradingFeature(global: .init(hue: 30, saturation: 40)))
    let (host, model) = try makeEditor(Self.feature(.slider(.saturation, 50), grading))
    model.toggleColorGradingExpansion()
    #expect(model.isColorGradingExpanded == false)

    model.setSection(.color, isOn: false, in: host.binding)
    model.setSection(.color, isOn: true, in: host.binding)
    #expect(model.isColorGradingExpanded)

    // Without a grading to put back, the group stays as it was.
    let (plainHost, plainModel) = try makeEditor(Self.feature(.slider(.saturation, 50)))
    plainModel.setSection(.color, isOn: false, in: plainHost.binding)
    plainModel.setSection(.color, isOn: true, in: plainHost.binding)
    #expect(plainModel.isColorGradingExpanded == false)
  }

  /// Crop mode replaces the adjustments with the crop panel; the inspector
  /// built afterwards reads these from the model.
  @Test func `Crop mode keeps which cards and whether the Color Grading group are expanded`() throws {
    let (host, model) = try makeEditor()
    model.toggleExpansion(of: .light)
    model.toggleExpansion(of: .effects)
    model.toggleColorGradingExpansion()

    model.enterCrop(in: host.binding)
    #expect(model.isCropping)
    model.leaveCrop()
    #expect(model.isCropping == false)

    #expect(model.expandedSections == [.color, .effects])
    #expect(model.isColorGradingExpanded)
    #expect(host.writes == 0)
  }

  // MARK: - Presets

  @Test func `Selecting the selected preset writes nothing`() throws {
    let (host, model) = try makeEditor()
    model.selectPreset(Self.preset, in: host.binding)
    model.selectPreset(Self.preset, in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature.effects.preset == Self.preset)
  }

  @Test func `Removing the filter writes once and leaves the painted blur`() throws {
    var opened = Self.plain
    opened.effects.preset = Self.preset
    opened.localBlur = Self.localBlur
    let (host, model) = try makeEditor(opened)

    model.selectPreset(nil, in: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.feature.effects.preset == nil)
    #expect(host.document.feature.localBlur == opened.localBlur)

    model.selectPreset(nil, in: host.binding)
    #expect(host.writes == 1, "Nothing left to remove.")
  }

  @Test func `Removing the filter is enabled once the image has loaded and a preset is selected`() throws {
    var opened = Self.plain
    opened.effects.preset = Self.preset
    let (host, model) = try makeEditor(opened)
    #expect(model.canRemoveFilter(host.document, isLoaded: false) == false)
    #expect(model.canRemoveFilter(host.document, isLoaded: true))

    let (plainHost, plainModel) = try makeEditor()
    #expect(plainModel.canRemoveFilter(plainHost.document, isLoaded: true) == false)
  }

  // MARK: - Zoom

  @Test func `The zoom actions go to the canvas's commands, and the zoom is the one the canvas reports`() throws {
    @MainActor
    final class Calls {
      var log: [String] = []
    }
    let calls = Calls()
    let (_, model) = try makeEditor()
    // Before the canvas area fills them, the commands do nothing.
    model.zoomIn()
    model.setZoomFraction(0.5)

    model.canvasCommands = CanvasCommands(
      zoomIn: { calls.log.append("in") },
      zoomOut: { calls.log.append("out") },
      zoomToFit: { calls.log.append("fit") },
      zoomToFraction: { calls.log.append("fraction \($0)") },
      resetCrop: { calls.log.append("reset crop") },
      rotateCounterclockwise: { calls.log.append("rotate counterclockwise") },
      rotateClockwise: { calls.log.append("rotate clockwise") },
      applyPendingCrop: { calls.log.append("apply pending crop") }
    )
    model.zoomIn()
    model.zoomOut()
    model.zoomToFit()
    model.setZoomFraction(0.25)
    #expect(calls.log == ["in", "out", "fit", "fraction 0.25"])
    #expect(model.zoom == nil, "The model shows the zoom the canvas reports, not one it supposes.")

    let zoom = ImageEditorCanvas.Zoom(scale: 1, fitScale: 0.5, maximumScale: 8, displayScale: 2)
    model.canvasDidReportZoom(zoom)
    #expect(model.zoom == zoom)
  }

  // MARK: - Analysis

  private static func request(
    exposure value: Double,
    over previewSource: PreviewSource
  ) -> AnalysisRequest {
    .init(previewSource: previewSource, feature: feature(.slider(.exposure, value)))
  }

  /// An analysis that its pixel count tells apart.
  private static func analysis(_ marker: Int) -> AnalysisResult {
    AnalysisResult(
      histogram: .init(red: [], green: [], blue: [], pixelCount: marker, shadowClipping: 0, highlightClipping: 0),
      outputSize: CGSize(width: 1, height: 1),
      color: { _ in nil }
    )
  }

  @Test func `The colour under the pointer comes from the latest analysis`() async throws {
    // Over a 20 × 40 output: red and green over blue and a transparent
    // quarter.
    let analysis = AnalysisResult(
      histogram: .init(red: [], green: [], blue: [], pixelCount: 3, shadowClipping: 0, highlightClipping: 0),
      outputSize: CGSize(width: 20, height: 40),
      color: { point in
        switch (point.x < 10, point.y < 20) {
        case (true, true):
          return .init(red: 255, green: 0, blue: 0)
        case (false, true):
          return .init(red: 0, green: 255, blue: 0)
        case (true, false):
          return .init(red: 0, green: 0, blue: 255)
        case (false, false):
          return nil
        }
      }
    )
    let (host, model) = try makeEditor(analyze: { _ in analysis })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    model.canvasDidReportPointer(CGPoint(x: 2, y: 3))
    #expect(model.pointerColor == nil, "No analysis yet.")

    model.requestAnalysis(Self.request(exposure: 0, over: previewSource))
    try await wait(until: { model.analysis != nil }, "The analysis never arrived.")
    #expect(model.pointerColor == .init(red: 255, green: 0, blue: 0))
    model.canvasDidReportPointer(CGPoint(x: 15, y: 3))
    #expect(model.pointerColor == .init(red: 0, green: 255, blue: 0))
    model.canvasDidReportPointer(CGPoint(x: 2, y: 30))
    #expect(model.pointerColor == .init(red: 0, green: 0, blue: 255))
    model.canvasDidReportPointer(CGPoint(x: 15, y: 30))
    #expect(model.pointerColor == nil, "Transparent.")
    model.canvasDidReportPointer(nil)
    #expect(model.pointerColor == nil)
  }

  @Test func `One analysis runs at a time, and the latest request waiting runs next`() async throws {
    let analyzer = Analyzer()
    let (host, model) = try makeEditor(analyze: { await analyzer.analyze($0) })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    let first = Self.request(exposure: 10, over: previewSource)
    let replaced = Self.request(exposure: 20, over: previewSource)
    let latest = Self.request(exposure: 30, over: previewSource)

    model.requestAnalysis(first)
    try await wait(until: { analyzer.requests == [first] }, "The first request never ran.")
    let loop = try #require(model.analysisTask)
    model.requestAnalysis(replaced)
    model.requestAnalysis(latest)
    #expect(model.analysisTask == loop, "No second loop starts.")
    #expect(analyzer.inFlight == 1)

    analyzer.answer(Self.analysis(1))
    try await wait(until: { model.analysis?.histogram.pixelCount == 1 }, "The first result never appeared.")
    try await wait(until: { analyzer.requests.count == 2 }, "The latest request never ran.")
    #expect(analyzer.requests == [first, latest], "The request the latest replaced never runs.")

    analyzer.answer(Self.analysis(3))
    try await wait(until: { model.analysis?.histogram.pixelCount == 3 }, "The latest result never appeared.")
    await loop.value
    #expect(analyzer.requests.count == 2)

    // The shown result answers its own request.
    model.requestAnalysis(latest)
    #expect(model.analysisTask == nil)
    #expect(analyzer.requests.count == 2)
  }

  @Test func `A request for the shown result while another runs runs after it`() async throws {
    let analyzer = Analyzer()
    let (host, model) = try makeEditor(analyze: { await analyzer.analyze($0) })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    let shown = Self.request(exposure: 10, over: previewSource)
    let other = Self.request(exposure: 20, over: previewSource)

    model.requestAnalysis(shown)
    try await wait(until: { analyzer.inFlight == 1 }, "The request never ran.")
    analyzer.answer(Self.analysis(1))
    await model.analysisTask?.value
    #expect(model.analysis?.histogram.pixelCount == 1)

    // A drag away and back while the analysis of the value away runs.
    model.requestAnalysis(other)
    try await wait(until: { analyzer.inFlight == 1 }, "The second request never ran.")
    model.requestAnalysis(shown)
    analyzer.answer(Self.analysis(2))
    try await wait(until: { analyzer.requests.count == 3 }, "The request the shown result does not answer never ran.")
    #expect(analyzer.requests == [shown, other, shown])
    analyzer.answer(Self.analysis(1))
    try await wait(until: { model.analysis?.histogram.pixelCount == 1 }, "The result of the latest request never appeared.")
  }

  @Test func `Nothing is analysed while the histogram is hidden`() async throws {
    let analyzer = Analyzer()
    let (host, model) = try makeEditor(analyze: { await analyzer.analyze($0) })
    let request = Self.request(exposure: 10, over: try await Fixtures.previewSource(of: host.document.source))

    model.requestAnalysis(nil)
    #expect(model.analysisTask == nil)

    // Hiding the histogram stops a running analysis, whose result is dropped.
    model.requestAnalysis(request)
    try await wait(until: { analyzer.inFlight == 1 }, "The request never ran.")
    let loop = try #require(model.analysisTask)
    model.requestAnalysis(nil)
    #expect(model.analysisTask == nil)
    analyzer.answer(Self.analysis(1))
    await loop.value
    #expect(model.analysis == nil)
    #expect(analyzer.requests == [request])
  }

  @Test func `A request stopped while it runs runs again when the editor reappears`() async throws {
    let analyzer = Analyzer()
    let (host, model) = try makeEditor(analyze: { await analyzer.analyze($0) })
    let request = Self.request(exposure: 10, over: try await Fixtures.previewSource(of: host.document.source))

    model.requestAnalysis(request)
    try await wait(until: { analyzer.inFlight == 1 }, "The request never ran.")
    let loop = try #require(model.analysisTask)
    model.editorDidDisappear()
    analyzer.answer(Self.analysis(1))
    await loop.value
    #expect(model.analysis == nil, "The stopped result is dropped.")

    // The canvas area requests the analysis again when it appears.
    model.requestAnalysis(request)
    try await wait(until: { analyzer.requests.count == 2 }, "The request did not run again.")
    analyzer.answer(Self.analysis(1))
    try await wait(until: { model.analysis?.histogram.pixelCount == 1 }, "The result never appeared.")
  }

  /// The model's own analysis, `OutputAnalysis.analyze`, over the preview
  /// source of a solid colour.
  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
  func `The analysis of a solid colour fills one bin per channel, and the pointer reads the colour`() async throws {
    let sRGB = (red: 200.0, green: 120.0, blue: 40.0)
    let color = CGColor(srgbRed: sRGB.red / 255, green: sRGB.green / 255, blue: sRGB.blue / 255, alpha: 1)
    let data = try Fixtures.makeJPEG(Fixtures.makeCGImage(width: 64, height: 48, color: color))
    let host = Host(ImageEditorDocument(source: try SourceImage(data: data)))
    let model = PhotoEditorModel(documentAtStart: host.document)
    let previewSource = try await Fixtures.previewSource(of: host.document.source)

    model.requestAnalysis(AnalysisRequest(previewSource: previewSource, feature: host.document.feature))
    try await wait(until: { model.analysis != nil }, "The analysis never arrived.")
    let analysis = try #require(model.analysis)
    #expect(analysis.outputSize == CGSize(width: 64, height: 48))
    let histogram = analysis.histogram
    for bins in [histogram.red, histogram.green, histogram.blue] {
      #expect(bins.count == 256)
      #expect(bins.filter { $0 > 0 }.count == 1)
      #expect(bins.max().map(Int.init) == histogram.pixelCount)
    }

    model.canvasDidReportPointer(CGPoint(x: 32, y: 24))
    let readout = try #require(model.pointerColor)
    // The colour in 8-bit Display P3, within the JPEG's rounding.
    let displayP3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
    let expected = try #require(color.converted(to: displayP3, intent: .defaultIntent, options: nil)?.components)
    let channels = [readout.red, readout.green, readout.blue].map(Double.init)
    for (channel, component) in zip(channels, expected) {
      #expect(abs(channel - (component * 255).rounded()) <= 3, "read \(readout)")
    }
    #expect(histogram.red[Int(readout.red)] > 0)
    #expect(histogram.green[Int(readout.green)] > 0)
    #expect(histogram.blue[Int(readout.blue)] > 0)

    model.canvasDidReportPointer(CGPoint(x: 64, y: 24))
    #expect(model.pointerColor == nil, "Off the output.")
  }

  /// The editor gives each image a model and a preview source of its own, so
  /// this is the second line of defence: pixels of another image are not the
  /// ones the document's feature is authored over.
  @Test func `A preview source of another image starts no analysis and no gray point solve`() async throws {
    let analyzer = Analyzer()
    let solver = GrayPointSolver()
    let (host, model) = try makeEditor(
      analyze: { await analyzer.analyze($0) },
      solveGrayPoint: { await solver.solve($0) }
    )
    let otherPreviewSource = try await Fixtures.previewSource(of: try Fixtures.makeImage())
    try #require(otherPreviewSource.source != host.document.source)

    model.requestAnalysis(AnalysisRequest(previewSource: otherPreviewSource, feature: host.document.feature))
    #expect(model.analysisTask == nil)

    model.preview(.slider(.exposure, 40), in: host.binding)
    model.beginGrayPointSampling()
    model.sampleGrayPoint(atOutputPoint: CGPoint(x: 10, y: 20), previewSource: otherPreviewSource, in: host.binding)
    #expect(model.grayPointTask == nil)
    #expect(model.grayPointSampling == .waiting, "Sampling waits for a click over this image.")
    #expect(host.writes == 0, "The click does not even write the live value.")

    // Give a task that should not have started the time to run.
    try await Task.sleep(for: .milliseconds(50))
    #expect(analyzer.requests.isEmpty)
    #expect(solver.requests.isEmpty)
    #expect(model.analysis == nil)
    // Nothing is in flight; were anything, it would end here rather than
    // hold the rest of the test.
    analyzer.answerAll(nil)
    solver.answerAll(.failure(.outsideImage))

    // The image's own preview source is analysed and solved over. Every
    // answer goes out, so that a request the guards let through by mistake
    // fails the expectations above instead of leaving this test waiting.
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    model.requestAnalysis(AnalysisRequest(previewSource: previewSource, feature: host.document.feature))
    try await wait(
      until: { analyzer.requests.contains { $0.previewSource == previewSource } },
      "The image's own request never ran."
    )
    analyzer.answerAll(Self.analysis(1))
    model.sampleGrayPoint(atOutputPoint: CGPoint(x: 10, y: 20), previewSource: previewSource, in: host.binding)
    let task = try #require(model.grayPointTask)
    try await wait(
      until: { solver.requests.contains { $0.previewSource == previewSource } },
      "The image's own solve never started."
    )
    solver.answerAll(.success(nil))
    await task.value
  }

  // MARK: - Gray point

  private static let balance = WhiteBalanceFeature(temperature: -800, tint: 12)

  /// Turns the gray point on, if it is off, and clicks the image. Returns the
  /// solve's task once `solver` holds the solve.
  private func clickGrayPoint(
    in host: Host,
    of model: PhotoEditorModel,
    over previewSource: PreviewSource,
    solvedBy solver: GrayPointSolver
  ) async throws -> Task<Void, Never> {
    let solved = solver.requests.count
    model.beginGrayPointSampling()
    model.sampleGrayPoint(atOutputPoint: CGPoint(x: 10, y: 20), previewSource: previewSource, in: host.binding)
    let task = try #require(model.grayPointTask)
    try await wait(until: { solver.requests.count == solved + 1 }, "The solve never started.")
    return task
  }

  @Test func `A gray point is written in one step and ends sampling`() async throws {
    let solver = GrayPointSolver()
    let (host, model) = try makeEditor(solveGrayPoint: { await solver.solve($0) })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    #expect(model.grayPointSampling == .off)
    model.beginGrayPointSampling()
    #expect(model.grayPointSampling == .waiting)

    let task = try await clickGrayPoint(in: host, of: model, over: previewSource, solvedBy: solver)
    #expect(model.grayPointSampling == .solving)
    let request = try #require(solver.requests.first)
    #expect(request.outputPoint == CGPoint(x: 10, y: 20))
    #expect(request.feature == host.document.feature)
    #expect(request.previewSource == previewSource)

    solver.answer(.success(Self.balance))
    await task.value
    #expect(host.writes == 1)
    #expect(host.document.feature.effects.whiteBalance == Self.balance)
    #expect(model.grayPointSampling == .off)

    var undone = host.document
    undone.undo()
    #expect(undone.feature == Self.plain)
  }

  @Test(arguments: GrayPointInterruption.allCases)
  func `A gray point solved while anything happens is dropped`(_ interruption: GrayPointInterruption) async throws {
    let solver = GrayPointSolver()
    let (host, model) = try makeEditor(solveGrayPoint: { await solver.solve($0) })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    let task = try await clickGrayPoint(in: host, of: model, over: previewSource, solvedBy: solver)

    switch interruption {
    case .preview:
      model.preview(.slider(.exposure, 40), in: host.binding)
    case .commit:
      model.commit(.slider(.exposure, 40), to: host.binding)
    case .outsideChange:
      host.document.feature.effects.saturation = SaturationFeature(value: 0.5)
      host.update(model)
    case .unreportedOutsideChange:
      host.document.feature.effects.saturation = SaturationFeature(value: 0.5)
    case .anotherImage:
      // The window binds a document of another image, without a new identity.
      host.document = try Fixtures.makeDocument(feature: Self.plain)
    case .revert:
      model.revertToOriginal(in: host.binding)
    case .disappearance:
      model.editorDidDisappear()
    }
    let document = host.document
    let writes = host.writes

    solver.answer(.success(Self.balance))
    await task.value
    #expect(host.writes == writes)
    #expect(host.document == document)
    switch interruption {
    case .revert, .disappearance:
      #expect(model.grayPointSampling == .off, "Revert and leaving the screen end the gray point.")
    case .preview, .commit, .outsideChange, .unreportedOutsideChange, .anotherImage:
      #expect(model.grayPointSampling == .waiting, "Sampling waits for another click.")
    }
  }

  @Test func `A rejected gray point shows, and a click while it shows solves again`() async throws {
    let solver = GrayPointSolver()
    let (host, model) = try makeEditor(solveGrayPoint: { await solver.solve($0) })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    let rejected = try await clickGrayPoint(in: host, of: model, over: previewSource, solvedBy: solver)
    solver.answer(.failure(.tooDark))
    await rejected.value
    #expect(model.grayPointSampling == .rejected(.tooDark))
    #expect(host.writes == 0)

    let solved = try await clickGrayPoint(in: host, of: model, over: previewSource, solvedBy: solver)
    #expect(model.grayPointSampling == .solving)
    solver.answer(.success(Self.balance))
    await solved.value
    #expect(host.writes == 1)
    #expect(model.grayPointSampling == .off)
  }

  @Test func `A rejection shows for a moment, then sampling waits for another click`() async throws {
    let solver = GrayPointSolver()
    let (host, model) = try makeEditor(solveGrayPoint: { await solver.solve($0) })
    let previewSource = try await Fixtures.previewSource(of: host.document.source)
    let task = try await clickGrayPoint(in: host, of: model, over: previewSource, solvedBy: solver)
    solver.answer(.failure(.tooBright))
    await task.value
    #expect(model.grayPointSampling == .rejected(.tooBright))

    try await wait(until: { model.grayPointSampling == .waiting }, "The rejection never ended.")
    #expect(host.writes == 0)
  }

  @Test func `Starting the gray point ends Show Original, and Revert ends the gray point`() throws {
    let (host, model) = try makeEditor(Self.feature(.slider(.exposure, 40)))
    model.setComparing(true)
    model.beginGrayPointSampling()
    #expect(model.isComparing == false)
    #expect(model.grayPointSampling == .waiting)

    model.cancelGrayPointSampling()
    #expect(model.grayPointSampling == .off)

    model.beginGrayPointSampling()
    model.revertToOriginal(in: host.binding)
    #expect(model.grayPointSampling == .off)
    #expect(host.writes == 1)
  }

  // MARK: - RAW

  /// A host of a document of a new RAW image with `feature`, opened with
  /// `rawDevelopment`, and the model of an editor that opens it.
  private func makeRAWEditor(
    _ feature: ImageEditorFeature = Fixtures.rawPlain,
    rawDevelopment: RAWDevelopment = RAWDevelopment(),
    solveGrayPoint: @escaping @Sendable (GrayPointRequest) async -> Result<WhiteBalanceFeature?, GrayPoint.Rejection> = {
      _ in .success(nil)
    }
  ) throws -> (host: Host, model: PhotoEditorModel) {
    let host = Host(try Fixtures.makeRAWDocument(feature: feature, rawDevelopment: rawDevelopment))
    let model = PhotoEditorModel(
      documentAtStart: host.document,
      analyze: { _ in nil },
      solveGrayPoint: solveGrayPoint
    )
    return (host, model)
  }

  /// The exposure, in EV, that Exposure's slider value writes.
  private static func exposureEV(_ sliderValue: Double) -> Float {
    Float(sliderValue / 100 * 1.8)
  }

  @Test func `On a RAW photo an Exposure drag shows live and writes the development once, leaving the feature`() throws {
    let (host, model) = try makeRAWEditor()
    for value in stride(from: 10.0, through: 50, by: 10) {
      model.preview(.slider(.exposure, value), in: host.binding)
    }
    #expect(host.writes == 0)
    #expect(host.document.rawDevelopment == RAWDevelopment())
    #expect(model.displayedEdit(of: host.document).rawDevelopment == RAWDevelopment(exposureEV: 0.9))
    #expect(model.displayedFeature(of: host.document) == Fixtures.rawPlain, "No exposure effect is shown as a value.")
    #expect(Adjustment.exposure.sliderValue(in: model.shownEdit(for: .light, in: host.document)) == 50)

    model.commit(.slider(.exposure, 60), to: host.binding)
    #expect(host.writes == 1)
    #expect(host.document.rawDevelopment == RAWDevelopment(exposureEV: Self.exposureEV(60)))
    #expect(host.document.feature == Fixtures.rawPlain, "No exposure effect is written.")
    #expect(model.switchState(of: .light, in: host.document) == .on)
  }

  @Test func `On a RAW photo the Light card's other rows write effects after development`() throws {
    let (host, model) = try makeRAWEditor(rawDevelopment: RAWDevelopment(exposureEV: 0.9))
    let parameters: [Adjustment] = [.contrast, .highlights, .shadows, .whites, .blacks]
    var expected = Fixtures.rawPlain
    for parameter in parameters {
      model.commit(.slider(parameter, 30), to: host.binding)
      parameter.apply(sliderValue: 30, to: &expected)
    }
    #expect(host.writes == parameters.count)
    #expect(host.document.feature == expected)
    #expect(host.document.rawDevelopment == RAWDevelopment(exposureEV: 0.9), "The development keeps its exposure.")
  }

  @Test func `One undo takes back one Exposure write on a RAW photo, and an undo by the window drops a drag`() throws {
    let (host, model) = try makeRAWEditor()
    model.commit(.slider(.exposure, 40), to: host.binding)
    host.update(model)
    model.commit(.slider(.exposure, 60), to: host.binding)
    host.update(model)
    #expect(host.writes == 2)

    var undone = host.document
    undone.undo()
    #expect(undone.rawDevelopment == RAWDevelopment(exposureEV: Self.exposureEV(40)))
    undone.undo()
    #expect(undone.rawDevelopment == RAWDevelopment())
    #expect(undone.feature == Fixtures.rawPlain)
    undone.redo()
    #expect(undone.rawDevelopment == RAWDevelopment(exposureEV: Self.exposureEV(40)))

    // The window undoes the development during a drag: the document wins,
    // and the drag's end writes nothing.
    model.preview(.slider(.exposure, 80), in: host.binding)
    host.document.undo()
    host.update(model)
    #expect(model.displayedEdit(of: host.document) == host.document.edit, "The live value is dropped.")
    model.commit(.slider(.exposure, 80), to: host.binding)
    #expect(host.writes == 2)
    #expect(host.document.rawDevelopment == RAWDevelopment(exposureEV: Self.exposureEV(40)))
  }

  @Test func `Switching Light off and on on a RAW photo writes its development's exposure each time`() throws {
    var feature = Fixtures.rawPlain
    feature.effects.contrast = ContrastFeature(value: 0.1)
    let (host, model) = try makeRAWEditor(feature, rawDevelopment: RAWDevelopment(exposureEV: 0.9))

    model.setSection(.light, isOn: false, in: host.binding)
    host.update(model)
    #expect(host.writes == 1)
    #expect(host.document.edit == PhotoEdit(feature: Fixtures.rawPlain, rawDevelopment: RAWDevelopment()))
    #expect(model.switchState(of: .light, in: host.document) == .off)
    #expect(
      Adjustment.exposure.sliderValue(in: model.shownEdit(for: .light, in: host.document)) == 50,
      "The dimmed row shows the kept exposure."
    )

    model.setSection(.light, isOn: true, in: host.binding)
    host.update(model)
    #expect(host.writes == 2)
    #expect(host.document.edit == PhotoEdit(feature: feature, rawDevelopment: RAWDevelopment(exposureEV: 0.9)))

    // Editing Exposure in the switched-off card switches it back on in the
    // same write.
    model.setSection(.light, isOn: false, in: host.binding)
    host.update(model)
    model.commit(.slider(.exposure, -50), to: host.binding)
    host.update(model)
    #expect(host.writes == 4)
    #expect(host.document.edit == PhotoEdit(feature: feature, rawDevelopment: RAWDevelopment(exposureEV: -0.9)))
    #expect(model.switches.isEmpty)
  }

  @Test func `Reset Section and Reset return a RAW photo's development, Reset its white balance too`() throws {
    let balance = RAWDevelopment.WhiteBalance.temperatureTint(kelvin: 5200, tint: 10)
    var feature = Fixtures.rawPlain
    feature.effects.contrast = ContrastFeature(value: 0.1)
    feature.effects.saturation = SaturationFeature(value: 0.5)
    let (host, model) = try makeRAWEditor(feature, rawDevelopment: RAWDevelopment(whiteBalance: balance, exposureEV: -0.9))

    #expect(model.canReset(.light, in: host.document))
    model.resetSection(.light, in: host.binding)
    host.update(model)
    #expect(host.writes == 1)
    #expect(host.document.rawDevelopment == RAWDevelopment(whiteBalance: balance), "Reset Section keeps the white balance.")
    #expect(host.document.feature.effects.contrast == nil)
    #expect(host.document.feature.effects.saturation == SaturationFeature(value: 0.5))
    #expect(model.canReset(.light, in: host.document) == false)

    #expect(model.canResetAdjustments(in: host.document))
    model.resetAdjustments(in: host.binding)
    host.update(model)
    #expect(host.writes == 2)
    #expect(host.document.edit == PhotoEdit(feature: Fixtures.rawPlain, rawDevelopment: RAWDevelopment()))
    #expect(model.canResetAdjustments(in: host.document) == false)

    // The development's white balance alone is no section's value, but
    // something Reset returns.
    let (balancedHost, balancedModel) = try makeRAWEditor(rawDevelopment: RAWDevelopment(whiteBalance: balance))
    #expect(balancedModel.canResetAnySection(in: balancedHost.document) == false)
    #expect(balancedModel.canResetAdjustments(in: balancedHost.document))
  }

  @Test func `Revert returns a RAW photo's development to the shooting settings in one step`() throws {
    let (host, model) = try makeRAWEditor(rawDevelopment: RAWDevelopment(exposureEV: 0.9))
    #expect(model.canRevert(host.document, isLoaded: true), "A development alone is something to revert.")

    model.revertToOriginal(in: host.binding)
    host.update(model)
    #expect(host.writes == 1)
    #expect(host.document.edit == PhotoEdit(feature: Fixtures.rawPlain, rawDevelopment: RAWDevelopment()))
    #expect(model.canRevert(host.document, isLoaded: true) == false)

    var undone = host.document
    undone.undo()
    #expect(undone.rawDevelopment == RAWDevelopment(exposureEV: 0.9))
  }

  /// No Brightroom API shows a development that is not written, so until the
  /// loader has developed the document's, the canvas draws the exposure its
  /// pixels lack as an effect, and the histogram measures that feature.
  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
  func `The canvas approximates the exposure its pixels lack until they are developed, and Show Original too`() async throws {
    let (host, model) = try makeRAWEditor()
    let asShot = try await Fixtures.previewSource(of: host.document.source)
    model.previewSourceDidLoad(asShot, rawDevelopment: RAWDevelopment())
    #expect(model.canvasFeature(of: host.document, previewSource: asShot) == Fixtures.rawPlain)

    // A drag over the shooting settings' pixels.
    model.preview(.slider(.exposure, 50), in: host.binding)
    let lacking = ExposureFeature(ev: Double(Float(0.9)))
    #expect(model.canvasFeature(of: host.document, previewSource: asShot).effects.exposure == lacking)

    // Written, the development is not developed yet: the photo keeps the
    // drag's last look rather than flashing back.
    model.commit(.slider(.exposure, 50), to: host.binding)
    host.update(model)
    #expect(model.canvasFeature(of: host.document, previewSource: asShot).effects.exposure == lacking)

    // Pixels the editor has not seen load are those of the development asked
    // for last, the document's; once their load is reported, they are known.
    let loader = PreviewSourceLoader(source: host.document.source)
    await loader.load(rawDevelopment: host.document.rawDevelopment)
    let developed = try #require(loader.previewSource)
    #expect(developed != asShot)
    #expect(model.canvasFeature(of: host.document, previewSource: developed) == Fixtures.rawPlain)
    model.previewSourceDidLoad(developed, rawDevelopment: host.document.rawDevelopment)
    #expect(model.developedPreview == .init(previewSource: developed, rawDevelopment: RAWDevelopment(exposureEV: 0.9)))
    #expect(model.canvasFeature(of: host.document, previewSource: developed) == Fixtures.rawPlain)

    // Show Original shows the shooting settings, which these pixels lack.
    model.setComparing(true)
    let undeveloped = ExposureFeature(ev: -Double(Float(0.9)))
    #expect(model.canvasFeature(of: host.document, previewSource: developed).effects.exposure == undeveloped)
    model.setComparing(false)

    // The window's undo: the pixels lack the shooting settings until the
    // loader develops them again.
    host.document.undo()
    host.update(model)
    #expect(model.canvasFeature(of: host.document, previewSource: developed).effects.exposure == undeveloped)

    // Pixels of another image are never recorded.
    let other = try await Fixtures.previewSource(of: try Fixtures.makeRAWImage())
    model.previewSourceDidLoad(other, rawDevelopment: RAWDevelopment())
    #expect(model.developedPreview?.previewSource == developed)
  }

  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
  func `A gray point on a RAW photo measures what the canvas shows, and a change of the development makes it stale`() async throws {
    let solver = GrayPointSolver()
    let (host, model) = try makeRAWEditor(solveGrayPoint: { await solver.solve($0) })
    let asShot = try await Fixtures.previewSource(of: host.document.source)
    model.previewSourceDidLoad(asShot, rawDevelopment: RAWDevelopment())
    model.commit(.slider(.exposure, 50), to: host.binding)
    host.update(model)

    // Clicked before the write is developed: the solve measures the
    // approximated exposure the canvas shows.
    let task = try await clickGrayPoint(in: host, of: model, over: asShot, solvedBy: solver)
    let request = try #require(solver.requests.last)
    #expect(request.feature == model.canvasFeature(of: host.document, previewSource: asShot))
    #expect(request.feature.effects.exposure == ExposureFeature(ev: Double(Float(0.9))))

    // The window's undo of the development alone, not reported yet, makes
    // the result stale.
    host.document.undo()
    let document = host.document
    let writes = host.writes
    solver.answer(.success(Self.balance))
    await task.value
    #expect(host.writes == writes)
    #expect(host.document == document)
    #expect(model.grayPointSampling == .waiting)
  }
}
