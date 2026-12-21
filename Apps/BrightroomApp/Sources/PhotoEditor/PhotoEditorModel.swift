//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import StateGraph
import SwiftUI

/// The state and actions of one editor, kept apart from its views so tests
/// can drive them without a window.
///
/// Actions take the binding and act on its latest document, writing it at most
/// once per completed operation. One operation is live at a time: any other
/// action first writes it as its own step, and an outside change or the editor
/// disappearing drops it. Either ends the operation for its control too: a
/// control still in it, such as a slider whose arrow key is held, previews and
/// writes nothing more until it ends the operation itself. The model never
/// keeps a binding (only the gray point's solve holds one, until its result is
/// applied or dropped), never writes a document of another image, and never
/// registers anything with an `UndoManager`: the window that hosts the editor
/// does.
///
/// In crop mode the canvas edits the crop and writes each completed crop
/// operation itself (`ImageEditorCanvas.appliesCropAfterEachOperation(_:)`),
/// through the binding the model gives it. The crop panel's controls change
/// the canvas's crop inputs (`crop`) or send it commands (`canvasCommands`),
/// and the model follows the crop guide the canvas reports. Any other action
/// while cropping first has the canvas write a crop operation in progress, as
/// its own write.
///
/// On a RAW photo, Exposure writes the development, which the loader then
/// develops again; until those pixels arrive, and during a drag, the canvas,
/// the histogram and the gray point show the exposure the edit has beyond
/// the pixels' development as a linear exposure before every effect
/// (`canvasFeature(of:previewSource:)`).
@MainActor
final class PhotoEditorModel {

  /// The toolbar's tools; the inspector shows the selected tool's controls.
  enum Tool: CaseIterable, Identifiable, Sendable {
    case adjust
    /// Crop mode: the canvas edits the crop, and the inspector shows the
    /// crop panel.
    case crop

    var id: Self { self }
  }

  /// A quarter turn's direction on screen.
  enum RotationDirection: Sendable {
    case counterclockwise
    case clockwise
  }

  /// The crop panel's state, which the canvas's crop inputs take.
  struct CropControls: Equatable {

    var aspectRatio: AspectRatioSelection = .init()

    /// The straighten angle the canvas takes: the straighten slider's while
    /// it is in an operation, otherwise the canvas's own, as its crop guide
    /// last reported it. nil until the canvas has reported a guide, which
    /// leaves the canvas's angle as it is.
    var straightenAngle: Angle?

    /// Whether the straighten slider is in an operation: the canvas then
    /// shows each angle without recording the crop, and records it when the
    /// operation ends.
    var isStraightening = false
  }

  /// Where the gray point of the White Balance Selector is. Every state but
  /// `off` samples: a click on the image solves the white balance there.
  enum GrayPointSampling: Equatable {
    case off
    /// Waiting for a click on the image.
    case waiting
    /// Solving the latest click.
    case solving
    /// Showing why the latest click gave no white balance, for
    /// `grayPointRejectionDuration`.
    case rejected(GrayPoint.Rejection)
  }

  /// A preview source the loader prepared, with the RAW development it was
  /// prepared for: nil for a bitmap.
  struct DevelopedPreview: Equatable {
    let previewSource: PreviewSource
    let rawDevelopment: RAWDevelopment?
  }

  /// What the histogram asks to analyse: the feature the canvas shows, over
  /// the preview source of the image it is authored over.
  struct AnalysisRequest: Equatable, Sendable {
    let previewSource: PreviewSource
    let feature: ImageEditorFeature
  }

  /// An analysis of what the canvas shows, as the histogram and the readout
  /// use it: made from an `OutputAnalysis`, or by tests.
  struct AnalysisResult: Sendable {

    let histogram: OutputAnalysis.Histogram

    /// The full-resolution size of the crop output the analysis covers.
    let outputSize: CGSize

    private let colorAtOutputPoint: @Sendable (_ outputPoint: CGPoint) -> OutputAnalysis.Color?

    /// - Parameter color: The colour at a point of the crop output, as
    ///   `color(at:)` gives it.
    init(
      histogram: OutputAnalysis.Histogram,
      outputSize: CGSize,
      color: @escaping @Sendable (_ outputPoint: CGPoint) -> OutputAnalysis.Color?
    ) {
      self.histogram = histogram
      self.outputSize = outputSize
      self.colorAtOutputPoint = color
    }

    init(_ analysis: OutputAnalysis) {
      self.init(
        histogram: analysis.histogram,
        outputSize: analysis.outputSize,
        color: { analysis.color(atOutputPoint: $0) }
      )
    }

    /// The colour at a point of the crop output (full resolution, top-left
    /// origin); nil outside the output or where it is transparent.
    func color(at outputPoint: CGPoint) -> OutputAnalysis.Color? {
      colorAtOutputPoint(outputPoint)
    }
  }

  /// A gray-point click to solve: a point of the crop output the canvas shows
  /// (full resolution, top-left origin), in the feature it was clicked on,
  /// over the preview source of the image that feature is authored over.
  struct GrayPointRequest: Sendable {
    let outputPoint: CGPoint
    let feature: ImageEditorFeature
    let previewSource: PreviewSource
  }

  /// The shortest time from the start of one output analysis to the start of
  /// the next.
  static let analysisInterval: Duration = .milliseconds(100)

  /// How long a rejected gray point shows before sampling waits for the next
  /// click again.
  static let grayPointRejectionDuration: Duration = .seconds(2)

  /// The straighten slider's range, in degrees, as the iOS editor's.
  static let straightenRange: ClosedRange<Double> = -45...45

  /// How close to level, in degrees, the straighten slider levels the crop,
  /// as the iOS editor's slider does.
  static let straightenDeadZone = 0.5

  /// The image this model edits. `PhotoEditorView` gives each image a model
  /// of its own (`.id(document.source)`).
  let source: SourceImage

  /// The calculations the editor renders its adjustments with. The canvas,
  /// the filter swatches, the histogram's analysis and the gray point all
  /// take this one, so each shows or measures the pixels the others show.
  let adjustmentRendering: AdjustmentRendering

  // Observable state. A node notifies on every set, so only changed values
  // are assigned.

  /// Decides what is written and when, and holds the live value.
  @GraphStored private(set) var session: EditorSession
  @GraphStored private(set) var switches: AdjustmentSection.Switches = .init()
  @GraphStored private(set) var expandedSections: Set<AdjustmentSection>
  /// Whether the Color card's Color Grading group is expanded within the
  /// card.
  @GraphStored private(set) var isColorGradingExpanded: Bool
  /// The tool whose controls the inspector shows; nil while it is hidden.
  @GraphStored private(set) var selectedTool: Tool?
  /// The tool whose controls the inspector holds: the selected tool, and
  /// while the inspector hides, the one it showed, so that it hides with
  /// what it showed.
  @GraphStored private(set) var inspectorTool: Tool
  /// The crop panel's state.
  @GraphStored private(set) var crop: CropControls = .init()
  /// Show Original, as the toolbar toggles it.
  @GraphStored private(set) var isComparing: Bool = false
  /// Show Original while M is held.
  @GraphStored private(set) var isHoldingOriginal: Bool = false
  @GraphStored private(set) var isHistogramVisible: Bool = true
  @GraphStored private(set) var isFilterStripVisible: Bool = true
  /// The gray point, which the White Balance Selector starts and a solved
  /// white balance ends.
  @GraphStored private(set) var grayPointSampling: GrayPointSampling = .off
  /// The canvas's zoom as it last reported it; nil until it has.
  @GraphStored private(set) var zoom: ImageEditorCanvas.Zoom?
  /// The crop-output pixel under the pointer as the canvas last reported it;
  /// nil off the image.
  @GraphStored private(set) var pointerOutputPoint: CGPoint?
  /// The latest analysis of what the canvas shows; nil until one arrives.
  @GraphStored private(set) var analysis: AnalysisResult?
  /// The preview source the loader last finished preparing for the editor,
  /// with its development; nil until one is prepared.
  @GraphStored private(set) var developedPreview: DevelopedPreview?

  /// The zoom and crop commands of the canvas the editor shows. The canvas
  /// area fills them from its `ImageEditorCanvasReader` when it appears;
  /// tests set their own.
  var canvasCommands: CanvasCommands = .inactive

  // What the adjustments inspector's views hold, kept here because crop mode
  // replaces the inspector with the crop panel: the inspector built when crop
  // mode ends starts from these, so it comes back as it was. Not observed,
  // as the inspector reads them only when it builds its views.

  /// How far the adjustments inspector is scrolled: the top of its visible
  /// area, in its content.
  var adjustmentsScrollOffset: CGFloat = 0

  /// The Color Grading layout the group last showed; nil until it shows.
  var colorGradingMode: ColorGradingControls.Mode?

  /// The tool selected when crop mode began, which leaving crop mode selects
  /// again; nil when the inspector was hidden.
  private var toolBeforeCrop: Tool?

  /// Whether the model ended the straighten slider's operation before the
  /// slider did: another action, or an outside change. Until the slider ends
  /// it, its previews and its end change nothing, so a key held across the
  /// action brings back no angle from before it.
  private var hasEndedStraightening = false

  /// The control whose operation has previewed and not ended; nil while none
  /// has. Its value is live unless it leaves the document's edit as it is,
  /// such as a held arrow key stepped back to the document's value.
  private var openOperation: AdjustmentChange.Key?

  /// The control whose operation the model ended before the control did:
  /// another action wrote it as its own step, or an outside change dropped
  /// it. Until the control ends it (`commit(_:to:)` or
  /// `endOperation(_:in:)`), its previews show nothing and its end writes
  /// nothing, so a key held across that action brings nothing back from
  /// before it.
  private var endedOperation: AdjustmentChange.Key?

  /// The edit of the editor's latest write, kept until the next reported
  /// change of the edit (`documentDidChange(from:to:)`), which it tells apart
  /// from outside changes.
  private var lastWrittenEdit: PhotoEdit?

  /// Counts what makes a gray point solved meanwhile stale: every preview,
  /// every write, and every drop of the live value (an outside change, the
  /// editor disappearing).
  private var generation = 0

  private let analyze: @Sendable (AnalysisRequest) async -> AnalysisResult?

  private let solveGrayPoint: @Sendable (GrayPointRequest) async -> Result<WhiteBalanceFeature?, GrayPoint.Rejection>

  /// The solve of the latest gray-point click. It holds the binding until its
  /// result is applied or dropped. Internal so tests can await it.
  private(set) var grayPointTask: Task<Void, Never>?

  /// Ends the rejection a gray point shows.
  private var grayPointRejectionTask: Task<Void, Never>?

  /// The request whose result `analysis` holds.
  private var analyzedRequest: AnalysisRequest?

  /// The request the running analysis loop takes next.
  private var pendingAnalysisRequest: AnalysisRequest?

  /// The loop that runs analysis requests; nil while none runs. Internal so
  /// tests can await it.
  private(set) var analysisTask: Task<Void, Never>?

  /// Creates the model of an editor that opens `documentAtStart`. It only
  /// stores state, because a view's `State(initialValue:)` evaluates it on
  /// every initialization.
  ///
  /// - Parameters:
  ///   - selectedTool: The tool the editor opens with. An editor that opens
  ///     in crop mode leaves it for Adjust.
  ///   - adjustmentRendering: The calculations the editor renders its
  ///     adjustments with: GradingKit's, unless a test of the editor's logic
  ///     passes another, such as Brightroom's `.standard`.
  ///   - analyze: Analyses a request off the main actor; nil analyses it with
  ///     `OutputAnalysis` and `adjustmentRendering`. Tests pass their own.
  ///   - solveGrayPoint: Solves a gray-point click off the main actor; nil
  ///     solves it with `GrayPoint` and `adjustmentRendering`. Tests pass
  ///     their own.
  init(
    documentAtStart: ImageEditorDocument,
    selectedTool: Tool? = .adjust,
    adjustmentRendering: AdjustmentRendering = .gradingKit,
    analyze: (@Sendable (AnalysisRequest) async -> AnalysisResult?)? = nil,
    solveGrayPoint: (@Sendable (GrayPointRequest) async -> Result<WhiteBalanceFeature?, GrayPoint.Rejection>)? = nil
  ) {
    self.source = documentAtStart.source
    self.adjustmentRendering = adjustmentRendering
    self.session = EditorSession(source: documentAtStart.source)
    // The cards open by default, and those the opening document has values
    // in; the Color Grading group opens when the document has a grading.
    self.expandedSections = Set(
      AdjustmentSection.allCases.filter {
        $0.isExpandedByDefault || $0.hasValues(in: documentAtStart.edit)
      }
    )
    self.isColorGradingExpanded = documentAtStart.feature.effects.colorGrading != nil
    self.selectedTool = selectedTool
    self.inspectorTool = selectedTool ?? .adjust
    switch selectedTool {
    case .crop:
      self.toolBeforeCrop = .adjust
    case .adjust, nil:
      break
    }
    self.analyze = analyze ?? { request in
      await OutputAnalysis.analyze(
        request.feature,
        over: request.previewSource,
        adjustmentRendering: adjustmentRendering
      )
      .map(AnalysisResult.init)
    }
    self.solveGrayPoint = solveGrayPoint ?? { request in
      await GrayPoint.solve(
        at: request.outputPoint,
        in: request.feature,
        over: request.previewSource,
        // The ranges of the Temp and Tint sliders (`Adjustment.warmth` and
        // `.tint`), so the sliders show any white balance it solves.
        temperatureRange: -3000...3000,
        tintRange: -100...100,
        adjustmentRendering: adjustmentRendering
      )
    }
  }

  isolated deinit {
    analysisTask?.cancel()
    grayPointTask?.cancel()
    grayPointRejectionTask?.cancel()
  }

  // MARK: - Reading

  /// The edit the controls show: the document's, with the live value.
  func displayedEdit(of document: ImageEditorDocument) -> PhotoEdit {
    session.displayedEdit(of: document)
  }

  /// The feature of `displayedEdit(of:)`.
  func displayedFeature(of document: ImageEditorDocument) -> ImageEditorFeature {
    session.displayedFeature(of: document)
  }

  /// Whether the canvas shows the original, from the toggle or a held M.
  var showsOriginal: Bool {
    isComparing || isHoldingOriginal
  }

  /// Whether the editor is in crop mode: the canvas edits the crop, and the
  /// inspector shows the crop panel.
  var isCropping: Bool {
    switch selectedTool {
    case .crop:
      true
    case .adjust, nil:
      false
    }
  }

  /// What the canvas edits: the crop in crop mode, and otherwise nothing, so
  /// it views the output.
  var canvasTarget: ImageEditorCanvas.Target? {
    switch selectedTool {
    case .crop:
      .crop
    case .adjust, nil:
      nil
    }
  }

  /// The aspect ratio the canvas locks the crop to; nil for Freeform.
  var lockedAspectRatio: AspectRatio? {
    crop.aspectRatio.lockedAspectRatio(original: AspectRatio(source.pixelSize))
  }

  /// The zoom the zoom controls show and act from: the canvas's, as it last
  /// reported it, and nil in crop mode, where a pinch zooms the image under
  /// the crop guide instead, and the canvas reports no zoom and ignores the
  /// zoom commands. Its last zoom stays, so it is current again when crop
  /// mode ends.
  var viewerZoom: ImageEditorCanvas.Zoom? {
    switch selectedTool {
    case .crop:
      nil
    case .adjust, nil:
      zoom
    }
  }

  /// Whether Show Original can be turned on, from the toggle, the menu bar or
  /// a held M: once the image has loaded, and not in crop mode, where the
  /// canvas shows the whole image to crop.
  func canShowOriginal(isLoaded: Bool) -> Bool {
    isLoaded && isCropping == false
  }

  /// Whether the histogram shows. It is hidden in crop mode, where it would
  /// cover the crop guide's corner and describe an output the canvas does not
  /// show; `isHistogramVisible` keeps its state for afterwards.
  var showsHistogram: Bool {
    isHistogramVisible && isCropping == false
  }

  /// Whether the filter strip shows. It is hidden in crop mode, so the crop
  /// has the room and no filter changes in the middle of a crop;
  /// `isFilterStripVisible` keeps its state for afterwards.
  var showsFilterStrip: Bool {
    isFilterStripVisible && isCropping == false
  }

  /// Whether the gray point can start: once the image has loaded, and not in
  /// crop mode, where a click on the image edits the crop.
  func canSampleGrayPoint(isLoaded: Bool) -> Bool {
    isLoaded && isCropping == false
  }

  /// Whether Reset Crop has something to reset: the crop differs from the
  /// whole image, level and unturned, or its aspect ratio is locked.
  func canResetCrop(in document: ImageEditorDocument) -> Bool {
    document.hasCropChanges || lockedAspectRatio != nil
  }

  /// What Show Original shows: no preset, adjustments, painted blur or
  /// vignette, `effects.custom` kept, in the document's crop.
  func originalFeature(of document: ImageEditorDocument) -> ImageEditorFeature {
    ImageEditorFeature(
      effects: .init(custom: document.feature.effects.custom),
      crop: document.feature.crop
    )
  }

  /// What the canvas shows, over `previewSource`, the pixels it draws: the
  /// original while it is shown, otherwise the displayed edit.
  ///
  /// On a RAW photo, the exposure of that edit's development beyond the one
  /// the pixels were developed with shows as a linear exposure before every
  /// effect (`PhotoEdit.feature(forPixelsDevelopedWith:)`): a drag of
  /// Exposure, the time until a written development is developed, and the
  /// original, whose development is the shooting settings. The histogram and
  /// the gray point measure the same feature over the same pixels.
  func canvasFeature(
    of document: ImageEditorDocument,
    previewSource: PreviewSource?
  ) -> ImageEditorFeature {
    let edit = if showsOriginal {
      PhotoEdit(
        feature: originalFeature(of: document),
        rawDevelopment: document.rawDevelopment.map { _ in RAWDevelopment() }
      )
    } else {
      displayedEdit(of: document)
    }
    return edit.feature(forPixelsDevelopedWith: development(of: previewSource, in: document))
  }

  /// The RAW development `previewSource`'s pixels were prepared with: the one
  /// the editor recorded them for, and for pixels it has not recorded yet the
  /// document's. The loader publishes only the pixels of the latest
  /// development asked for, the editor and the canvas ask only for the
  /// document's, and the editor records pixels that arrive while its request
  /// waits even when a later write replaced the request, so pixels go
  /// unrecorded only until the editor's waiting request returns. nil for a
  /// bitmap.
  private func development(
    of previewSource: PreviewSource?,
    in document: ImageEditorDocument
  ) -> RAWDevelopment? {
    if let developedPreview, developedPreview.previewSource == previewSource {
      return developedPreview.rawDevelopment
    }
    return document.rawDevelopment
  }

  /// What `section`'s rows show: the displayed edit, with the kept values
  /// while the section is switched off.
  func shownEdit(
    for section: AdjustmentSection,
    in document: ImageEditorDocument
  ) -> PhotoEdit {
    switches.shownEdit(for: section, in: displayedEdit(of: document))
  }

  func switchState(
    of section: AdjustmentSection,
    in document: ImageEditorDocument
  ) -> AdjustmentSection.SwitchState? {
    switches.state(of: section, in: displayedEdit(of: document))
  }

  /// Whether `section` has values or kept values to reset.
  func canReset(
    _ section: AdjustmentSection,
    in document: ImageEditorDocument
  ) -> Bool {
    switchState(of: section, in: document) != nil
  }

  /// Whether Reset has something to reset: kept values, or a value it
  /// removes or returns (`AdjustmentSection.clearingAll(in:)`).
  func canResetAdjustments(in document: ImageEditorDocument) -> Bool {
    let edit = displayedEdit(of: document)
    return switches.isEmpty == false
      || AdjustmentSection.clearingAll(in: edit) != edit
  }

  /// Whether Reset Section has an item to enable: a section with values or
  /// kept values. Brightness or the blur alone, which no section has, gives
  /// Reset something to reset but Reset Section nothing.
  func canResetAnySection(in document: ImageEditorDocument) -> Bool {
    AdjustmentSection.allCases.contains { canReset($0, in: document) }
  }

  /// Whether Revert to Original is enabled: the image has loaded, and an
  /// effect or a RAW development other than the shooting settings is shown,
  /// or the crop differs from the whole image, level and unturned.
  func canRevert(_ document: ImageEditorDocument, isLoaded: Bool) -> Bool {
    isLoaded && (displayedEdit(of: document).hasAnyEffect || document.hasCropChanges)
  }

  /// Whether Remove Filter is enabled: the image has loaded and a preset is
  /// selected.
  func canRemoveFilter(_ document: ImageEditorDocument, isLoaded: Bool) -> Bool {
    isLoaded && document.feature.effects.preset != nil
  }

  /// The colour under the pointer in the latest analysis; nil off the image or
  /// without an analysis.
  var pointerColor: OutputAnalysis.Color? {
    guard let pointerOutputPoint else {
      return nil
    }
    return analysis?.color(at: pointerOutputPoint)
  }

  /// The binding the canvas writes through. A canvas change goes through the
  /// session like the controls' writes, and leaves the live value to its
  /// control. The canvas writes nothing while it only views the image.
  func canvasBinding(for document: Binding<ImageEditorDocument>) -> Binding<ImageEditorDocument> {
    Binding {
      document.wrappedValue
    } set: { changed in
      self.writeCanvasChange(changed, to: document)
    }
  }

  // MARK: - Operations

  /// Shows `change` without writing it, as the live value of its control.
  ///
  /// The operation of another control is first written as its own step,
  /// which ends it. In a switched-off section the kept values are applied
  /// before the change, so editing the section switches it back on. An
  /// operation the model has ended shows nothing.
  func preview(_ change: AdjustmentChange, in document: Binding<ImageEditorDocument>) {
    guard
      document.wrappedValue.source == source,
      change.key != endedOperation
    else {
      return
    }
    if let openOperation, openOperation != change.key {
      flush(document)
    }

    let switches = self.switches
    updateSession {
      $0.previewEdit(over: document.wrappedValue) { edit in
        edit = switches.shownEdit(for: change.section, in: edit)
        change.apply(to: &edit)
      }
    }
    openOperation = change.key
    generation += 1
    endComparing()
  }

  /// Writes `change` as one step, which ends its control's operation.
  ///
  /// Any edit of a section forgets the section's kept values, even one that
  /// leaves the section without values. The end of an operation the model
  /// ended first writes nothing: a key held across Revert or the window's undo
  /// leaves what they wrote alone.
  func commit(_ change: AdjustmentChange, to document: Binding<ImageEditorDocument>) {
    guard document.wrappedValue.source == source else {
      return
    }
    guard change.key != endedOperation else {
      endedOperation = nil
      return
    }
    preview(change, in: document)
    write(document)
    updateSwitches { $0.forget(change.section) }
  }

  /// Writes the live value only while the operation of `key` is in progress.
  /// A deferred end passes its operation's key, never a value, so it writes
  /// nothing once the operation has been written, dropped or replaced.
  func endOperation(
    _ key: AdjustmentChange.Key,
    in document: Binding<ImageEditorDocument>
  ) {
    guard key != endedOperation else {
      endedOperation = nil
      return
    }
    guard openOperation == key else {
      return
    }
    write(document)
  }

  // MARK: - Actions

  /// Switches `section` off, keeping its values, or on, writing the kept values
  /// back and expanding its card, and the Color Grading group for a grading
  /// it puts back: one write either way. Switching on with nothing kept writes
  /// nothing.
  func setSection(
    _ section: AdjustmentSection,
    isOn: Bool,
    in document: Binding<ImageEditorDocument>
  ) {
    guard beginAction(on: document) else {
      return
    }
    if isOn {
      guard let kept = switches.keptEdit(for: section) else {
        return
      }
      updateSwitches { $0.forget(section) }
      write(document) { section.copyMembers(from: kept, to: &$0.edit) }
      if expandedSections.contains(section) == false {
        expandedSections.insert(section)
      }
      if section == .color, kept.feature.effects.colorGrading != nil, isColorGradingExpanded == false {
        isColorGradingExpanded = true
      }
    } else {
      let edit = document.wrappedValue.edit
      updateSwitches { $0.keep(section, from: edit) }
      write(document) { section.clear(in: &$0.edit) }
    }
  }

  /// Removes `section`'s values in one write and forgets its kept values. With
  /// only kept values, nothing is written and its switch goes.
  func resetSection(
    _ section: AdjustmentSection,
    in document: Binding<ImageEditorDocument>
  ) {
    guard beginAction(on: document) else {
      return
    }
    updateSwitches { $0.forget(section) }
    write(document) { section.clear(in: &$0.edit) }
  }

  /// Returns the color grading to neutral, as the Color Grading group's Reset
  /// does: in one write, or, while Color is switched off, by forgetting the
  /// kept grading and writing nothing, as resetting a section with only kept
  /// values does. It never puts the card's other kept values back on the
  /// photo.
  func resetColorGrading(in document: Binding<ImageEditorDocument>) {
    guard beginAction(on: document) else {
      return
    }
    switch switchState(of: .color, in: document.wrappedValue) {
    case .off:
      updateSwitches { $0.forgetColorGrading() }
    case .on, nil:
      write(document) { $0.feature.effects.colorGrading = nil }
    }
  }

  /// Removes every section's values, and brightness and the blur of the whole
  /// photo, which no section shows, and returns a RAW photo's development to
  /// the shooting settings (`AdjustmentSection.clearingAll(in:)`), in one
  /// write, a step of its own. The preset, the crop, the painted blur,
  /// `sharpen`, `unsharpMask`, `fade` and `effects.custom` stay.
  func resetAdjustments(in document: Binding<ImageEditorDocument>) {
    guard beginAction(on: document) else {
      return
    }
    updateSwitches { $0.forgetAll() }
    let cleared = AdjustmentSection.clearingAll(in: document.wrappedValue.edit)
    reset(document, to: cleared)
  }

  /// Writes the document's `revertEdit` as a step of its own, ends the gray
  /// point, and unlocks the crop's aspect ratio: the whole image the crop
  /// returns to has no ratio to keep, as the iOS editor's Reset releases a
  /// ratio the user picked.
  func revertToOriginal(in document: Binding<ImageEditorDocument>) {
    guard beginAction(on: document) else {
      return
    }
    updateSwitches { $0.forgetAll() }
    cancelGrayPointSampling()
    reset(document, to: document.wrappedValue.revertEdit)
    updateCrop { $0.aspectRatio.choice = .freeform }
  }

  /// Selects `preset`, or removes the filter with nil. Selecting the selected
  /// preset writes nothing.
  func selectPreset(_ preset: FilterFeature?, in document: Binding<ImageEditorDocument>) {
    guard beginAction(on: document) else {
      return
    }
    write(document) { $0.selectFilterPreset(preset) }
  }

  /// Follows a change of the binding's document, as `.onChange(of:)` reports
  /// it.
  ///
  /// A document of another image is ignored. An edit (a feature, or a RAW
  /// photo's development) other than the one the editor last wrote is an
  /// outside change, such as the window's undo: the document wins, and the
  /// live value is dropped. In crop mode it also ends the straighten slider's
  /// operation: the canvas drops the edit when the change moved the crop, and
  /// otherwise records it at the angle it shows and writes it after the
  /// change (Command-Z and Shift-Command-Z have it written before the
  /// window's undo or redo, `applyPendingCrop()`). Outside crop mode, a
  /// change that turns the output sideways or back turns the locked aspect
  /// ratio with it, as a rotation does, because the canvas turns its lock
  /// only in crop editing. A write is reported once, so a later change back
  /// to its edit, such as the window's redo, is an outside change too. Kept
  /// values of sections the document has values in again are forgotten.
  func documentDidChange(from old: ImageEditorDocument, to new: ImageEditorDocument) {
    guard new.source == source else {
      return
    }
    if new.edit != old.edit {
      if new.edit != lastWrittenEdit {
        dropLiveValue()
        switch selectedTool {
        case .crop:
          interruptStraightening()
        case .adjust, nil:
          if new.feature.crop.quarterTurn.isSideways != old.feature.crop.quarterTurn.isSideways {
            updateCrop { $0.aspectRatio.turn() }
          }
        }
      }
      lastWrittenEdit = nil
    }
    updateSwitches { $0.follow(new.edit) }
  }

  /// Records that the loader finished preparing `previewSource` for
  /// `rawDevelopment`, as the editor's own request returns: the canvas then
  /// draws it without approximating the development it was prepared for
  /// (`canvasFeature(of:previewSource:)`).
  func previewSourceDidLoad(_ previewSource: PreviewSource, rawDevelopment: RAWDevelopment?) {
    guard previewSource.source == source else {
      return
    }
    let loaded = DevelopedPreview(previewSource: previewSource, rawDevelopment: rawDevelopment)
    if developedPreview != loaded {
      developedPreview = loaded
    }
  }

  /// Stops the analysis and the gray point, drops the live value and ends a
  /// held M, as the editor leaves the screen. The canvas area requests the
  /// analysis again when it appears.
  func editorDidDisappear() {
    stopAnalysis()
    cancelGrayPointSampling()
    dropLiveValue()
    // The controls leave with the editor, so none is still in an operation
    // when it appears again.
    endedOperation = nil
    hasEndedStraightening = false
    updateCrop { $0.isStraightening = false }
    setHoldingOriginal(false)
  }

  // MARK: - View state

  /// Turns Show Original on or off. It does not turn on in crop mode, where
  /// the canvas shows the whole image to crop.
  func setComparing(_ comparing: Bool) {
    if comparing, isCropping {
      return
    }
    if isComparing != comparing {
      isComparing = comparing
    }
  }

  /// Starts or ends Show Original for a held M. It does not start in crop
  /// mode.
  func setHoldingOriginal(_ holding: Bool) {
    if holding, isCropping {
      return
    }
    if isHoldingOriginal != holding {
      isHoldingOriginal = holding
    }
  }

  func toggleExpansion(of section: AdjustmentSection) {
    expandedSections.formSymmetricDifference([section])
  }

  func toggleColorGradingExpansion() {
    isColorGradingExpanded.toggle()
  }

  /// Selects `tool`, showing its controls in the inspector, or hides the
  /// inspector with nil.
  ///
  /// Crop enters crop mode, as `enterCrop(in:)` does. Another tool, or nil,
  /// leaves crop mode for it: the canvas writes a crop operation still in
  /// progress as its editing target leaves the crop.
  func select(_ tool: Tool?, in document: Binding<ImageEditorDocument>) {
    switch tool {
    case .crop:
      enterCrop(in: document)
    case .adjust, nil:
      setTool(tool)
    }
  }

  /// Follows the inspector's presentation: hiding it deselects the tool,
  /// which leaves crop mode, and showing it selects Adjust unless a tool is
  /// selected.
  func setInspectorPresented(_ presented: Bool) {
    if presented {
      setTool(selectedTool ?? .adjust)
    } else {
      setTool(nil)
    }
  }

  func setHistogramVisible(_ visible: Bool) {
    if isHistogramVisible != visible {
      isHistogramVisible = visible
    }
  }

  func setFilterStripVisible(_ visible: Bool) {
    if isFilterStripVisible != visible {
      isFilterStripVisible = visible
    }
  }

  // MARK: - Canvas reports

  func canvasDidReportZoom(_ zoom: ImageEditorCanvas.Zoom) {
    if self.zoom != zoom {
      self.zoom = zoom
    }
  }

  func canvasDidReportPointer(_ point: CGPoint?) {
    if pointerOutputPoint != point {
      pointerOutputPoint = point
    }
  }

  /// Follows the crop guide the canvas reports, so the crop panel shows the
  /// canvas's own changes.
  ///
  /// In crop mode the panel takes the guide's lock: a reset unlocks it, a
  /// turn turns it, and a crop the canvas loads without the locked ratio
  /// unlocks it. Outside crop mode the canvas only holds the lock it is
  /// given, so its lock is not followed there. In every mode the straighten
  /// angle follows the guide's while the slider is in no operation, and a
  /// choice without an orientation (Freeform, Square) takes the orientation
  /// of the guide's output.
  func cropGuideDidChange(_ guide: ImageEditorCanvas.CropGuide) {
    let original = AspectRatio(source.pixelSize)
    let isCropping = isCropping
    updateCrop { crop in
      if isCropping {
        crop.aspectRatio.follow(guide.lockedAspectRatio, original: original)
      }
      guard let pendingCrop = guide.pendingCrop else {
        return
      }
      crop.aspectRatio.followOutput(size: pendingCrop.outputGeometry(in: .zero).outputBounds.size)
      // While the slider is in an operation it owns the angle, so a guide
      // reported for an earlier angle cannot move it back.
      if crop.isStraightening == false {
        crop.straightenAngle = Angle(radians: pendingCrop.straightenRadians)
      }
    }
  }

  // MARK: - Crop

  /// Enters crop mode, an action: a live value is first written as its own
  /// step, Show Original and the gray point end, and the analysis stops while
  /// the histogram is hidden. The canvas then edits the crop, and the
  /// inspector shows the crop panel. Leaving crop mode selects the tool
  /// selected now again.
  func enterCrop(in document: Binding<ImageEditorDocument>) {
    guard isCropping == false, beginAction(on: document) else {
      return
    }
    cancelGrayPointSampling()
    stopAnalysis()
    toolBeforeCrop = selectedTool
    setTool(.crop)
  }

  /// Leaves crop mode for the tool selected when it began: Adjust, or the
  /// inspector hidden. The canvas writes a crop operation still in progress
  /// as its editing target leaves the crop.
  func leaveCrop() {
    guard isCropping else {
      return
    }
    setTool(toolBeforeCrop)
  }

  /// Leaves crop mode in crop mode, and enters it otherwise: C, and the
  /// Image menu's Crop.
  func toggleCrop(in document: Binding<ImageEditorDocument>) {
    if isCropping {
      leaveCrop()
    } else {
      enterCrop(in: document)
    }
  }

  /// Turns the output a further quarter in `direction` on screen; the
  /// selection keeps its pixels.
  ///
  /// In crop mode the canvas turns the crop it shows, turning a locked ratio
  /// with it, writes it, and reports the turned lock. Otherwise it is an
  /// action that writes `crop.quarterTurn` turned in one write, after a live
  /// value as its own step; the locked ratio turns with an output that turns
  /// sideways, so crop mode next loads the turned crop under the turned lock.
  func rotate(_ direction: RotationDirection, in document: Binding<ImageEditorDocument>) {
    switch selectedTool {
    case .crop:
      guard document.wrappedValue.source == source else {
        return
      }
      interruptStraightening()
      switch direction {
      case .counterclockwise:
        canvasCommands.rotateCounterclockwise()
      case .clockwise:
        canvasCommands.rotateClockwise()
      }
    case .adjust, nil:
      guard beginAction(on: document) else {
        return
      }
      let quarterTurn = document.wrappedValue.feature.crop.quarterTurn
      let turned = quarterTurn.turned(direction)
      write(document) { $0.feature.crop.quarterTurn = turned }
      if turned.isSideways != quarterTurn.isSideways {
        updateCrop { $0.aspectRatio.turn() }
      }
    }
  }

  /// Resets the crop to the whole image, level and unturned, and unlocks its
  /// aspect ratio, in crop mode. The canvas writes the reset crop and reports
  /// the guide, which the panel follows.
  func resetCrop() {
    guard isCropping else {
      return
    }
    interruptStraightening()
    canvasCommands.resetCrop()
  }

  /// Locks the crop to `choice`'s ratio, in the selection's orientation, or
  /// unlocks it with Freeform. The canvas fits the crop and writes it.
  func selectAspectRatio(_ choice: AspectRatioSelection.Choice) {
    guard crop.aspectRatio.choice != choice else {
      return
    }
    interruptStraightening()
    updateCrop { $0.aspectRatio.choice = choice }
  }

  /// Locks the chosen ratio in `orientation`. The canvas fits the crop and
  /// writes it.
  func setAspectRatioOrientation(_ orientation: AspectRatioSelection.Orientation) {
    guard crop.aspectRatio.orientation != orientation else {
      return
    }
    interruptStraightening()
    updateCrop { $0.aspectRatio.orientation = orientation }
  }

  /// Shows `degrees` of straightening on the canvas without recording the
  /// crop: the straighten slider's value in progress. Within
  /// `straightenDeadZone` of level is level. An operation the model ended
  /// shows nothing.
  func previewStraightenAngle(_ degrees: Double) {
    guard hasEndedStraightening == false else {
      return
    }
    updateCrop {
      $0.straightenAngle = Self.straightenAngle(degrees)
      $0.isStraightening = true
    }
  }

  /// Ends the straighten slider's operation at `degrees`: the canvas records
  /// the crop at that angle and writes it. The end of an operation the model
  /// ended changes nothing.
  func endStraightening(at degrees: Double) {
    guard hasEndedStraightening == false else {
      hasEndedStraightening = false
      return
    }
    updateCrop {
      $0.straightenAngle = Self.straightenAngle(degrees)
      $0.isStraightening = false
    }
  }

  /// Ends the straighten slider's operation at the angle it shows: a
  /// deferred end, which carries no value. The end of an operation the model
  /// ended changes nothing.
  func endStraightening() {
    guard hasEndedStraightening == false else {
      hasEndedStraightening = false
      return
    }
    updateCrop { $0.isStraightening = false }
  }

  /// The angle the straighten slider's `degrees` stand for: within
  /// `straightenDeadZone` of level is level.
  private static func straightenAngle(_ degrees: Double) -> Angle {
    let clamped = min(max(degrees, straightenRange.lowerBound), straightenRange.upperBound)
    if abs(clamped) < straightenDeadZone {
      return .zero
    }
    return .degrees(clamped)
  }

  /// In crop mode, ends a crop operation in progress, written as its own
  /// step: the straighten slider's, and on the canvas a guide resize, an
  /// image move or a run of arrow keys.
  ///
  /// An action calls it before it writes the document, which would otherwise
  /// drop the operation. Command-Z and Shift-Command-Z call it before the
  /// window's undo or redo runs (`UndoKeyMonitor`): to the canvas an undo is
  /// an outside change, which drops the operation when it moves the crop, and
  /// otherwise lets the operation end and write after the undo, clearing
  /// Redo. Written first, the operation is the step Undo takes back.
  func applyPendingCrop() {
    guard isCropping else {
      return
    }
    interruptStraightening()
    canvasCommands.applyPendingCrop()
  }

  /// Ends the straighten slider's operation before the slider does. The
  /// canvas ends the edit at the angle it shows, and the slider's later
  /// previews and its end change nothing.
  private func interruptStraightening() {
    guard crop.isStraightening else {
      return
    }
    hasEndedStraightening = true
    updateCrop { $0.isStraightening = false }
  }

  /// Selects `tool`, and keeps it as what the inspector holds. Leaving crop
  /// mode ends the straighten slider's operation.
  private func setTool(_ tool: Tool?) {
    guard selectedTool != tool else {
      return
    }
    if isCropping {
      interruptStraightening()
    }
    selectedTool = tool
    if let tool, inspectorTool != tool {
      inspectorTool = tool
    }
  }

  // MARK: - Analysis

  /// Analyses what the canvas shows. The canvas area passes nil while the
  /// histogram is hidden or the image has not loaded, which stops the analysis.
  ///
  /// One analysis runs at a time, off the main actor, and one starts at most
  /// every `analysisInterval`. The latest request always runs, and a request
  /// the shown result answers runs nothing. A request over the preview source
  /// of another image runs nothing either: its pixels are not the ones the
  /// feature is authored over.
  func requestAnalysis(_ request: AnalysisRequest?) {
    guard let request else {
      stopAnalysis()
      return
    }
    guard request.previewSource.source == source else {
      return
    }
    // A running loop's result replaces the shown one, so a request the shown
    // result answers waits for it too; the loop skips the request if the shown
    // result still answers it when its turn comes.
    if request == analyzedRequest, analysisTask == nil {
      return
    }
    pendingAnalysisRequest = request
    if analysisTask == nil {
      startAnalysis()
    }
  }

  /// Stops analysing. The shown result stays, so a request stopped while it
  /// ran runs again when it is requested again.
  func stopAnalysis() {
    analysisTask?.cancel()
    analysisTask = nil
    pendingAnalysisRequest = nil
  }

  /// Starts the loop that runs the pending requests one at a time, until none
  /// is left.
  private func startAnalysis() {
    let analyze = analyze
    let interval = Self.analysisInterval
    analysisTask = Task { [weak self] in
      while Task.isCancelled == false, let request = self?.takePendingAnalysisRequest() {
        let start = ContinuousClock.now
        let analysis = await analyze(request)
        // A stopped loop leaves the shown result as it is.
        guard Task.isCancelled == false else {
          return
        }
        self?.show(analysis, of: request)
        // Requests that arrive meanwhile wait, and only the latest runs.
        try? await Task.sleep(until: start + interval, clock: .continuous)
      }
    }
  }

  /// Takes the pending request; nil, which ends the loop, when none is pending
  /// or the shown result answers it.
  private func takePendingAnalysisRequest() -> AnalysisRequest? {
    let request = pendingAnalysisRequest
    pendingAnalysisRequest = nil
    guard let request, request != analyzedRequest else {
      analysisTask = nil
      return nil
    }
    return request
  }

  private func show(_ analysis: AnalysisResult?, of request: AnalysisRequest) {
    self.analysis = analysis
    analyzedRequest = request
  }

  // MARK: - Gray point

  /// Starts the gray point, as the White Balance Selector does: a click on
  /// the image then sets the white balance that makes that area neutral.
  /// Ends Show Original. It does not start in crop mode, where a click on the
  /// image edits the crop.
  func beginGrayPointSampling() {
    guard grayPointSampling == .off, isCropping == false else {
      return
    }
    endComparing()
    setGrayPointSampling(.waiting)
  }

  /// Ends the gray point and drops a solve in progress.
  func cancelGrayPointSampling() {
    grayPointTask?.cancel()
    grayPointTask = nil
    grayPointRejectionTask?.cancel()
    grayPointRejectionTask = nil
    setGrayPointSampling(.off)
  }

  /// Samples the gray point at `point` of the crop output (full resolution,
  /// top-left origin), while the gray point is on.
  ///
  /// A click over the preview source of another image does nothing: its
  /// pixels are not the ones the document's feature is authored over. A live
  /// value is first written as its own step. The solve runs off the main
  /// actor in a task the model owns, which holds `document` until its result
  /// is applied or dropped. A white balance is written in one step and ends
  /// the gray point; a rejection shows for `grayPointRejectionDuration` and
  /// sampling goes on. The result is dropped, and sampling waits for another
  /// click, when anything was previewed or written since the click, an
  /// outside change dropped the live value, or the binding shows another
  /// image or another edit. Revert, leaving the screen and turning the gray
  /// point off end the gray point instead. The solve measures what the canvas
  /// shows over `previewSource` (`canvasFeature(of:previewSource:)`), so on a
  /// RAW photo still being developed it measures the approximated exposure.
  func sampleGrayPoint(
    atOutputPoint point: CGPoint,
    previewSource: PreviewSource,
    in document: Binding<ImageEditorDocument>
  ) {
    guard
      grayPointSampling != .off,
      previewSource.source == source,
      beginAction(on: document)
    else {
      return
    }

    generation += 1
    let generation = self.generation
    let edit = document.wrappedValue.edit
    let request = GrayPointRequest(
      outputPoint: point,
      feature: canvasFeature(of: document.wrappedValue, previewSource: previewSource),
      previewSource: previewSource
    )
    let solve = solveGrayPoint

    // A click while another solves or a rejection shows replaces it.
    grayPointTask?.cancel()
    grayPointRejectionTask?.cancel()
    grayPointRejectionTask = nil
    setGrayPointSampling(.solving)
    grayPointTask = Task { [weak self] in
      let result = await solve(request)
      guard Task.isCancelled == false else {
        return
      }
      self?.finishGrayPoint(result, generation: generation, over: edit, in: document)
    }
  }

  /// Applies the result of the click counted as `generation`, solved over
  /// `edit`, unless it is stale.
  private func finishGrayPoint(
    _ result: Result<WhiteBalanceFeature?, GrayPoint.Rejection>,
    generation: Int,
    over edit: PhotoEdit,
    in document: Binding<ImageEditorDocument>
  ) {
    // The edit catches an outside change that `.onChange(of:)` has not
    // reported yet, which it does on the editor's next update.
    guard
      generation == self.generation,
      document.wrappedValue.source == source,
      document.wrappedValue.edit == edit
    else {
      setGrayPointSampling(.waiting)
      return
    }

    switch result {
    case .success(let balance):
      setGrayPointSampling(.off)
      commit(.whiteBalance(balance), to: document)
    case .failure(let rejection):
      setGrayPointSampling(.rejected(rejection))
      let duration = Self.grayPointRejectionDuration
      grayPointRejectionTask = Task { [weak self] in
        try? await Task.sleep(for: duration)
        guard Task.isCancelled == false else {
          return
        }
        self?.endGrayPointRejection()
      }
    }
  }

  private func endGrayPointRejection() {
    if case .rejected = grayPointSampling {
      setGrayPointSampling(.waiting)
    }
  }

  private func setGrayPointSampling(_ sampling: GrayPointSampling) {
    if grayPointSampling != sampling {
      grayPointSampling = sampling
    }
  }

  // MARK: - Writing

  /// Begins an action other than a control's operation: writes the live value
  /// as its own step, ends Show Original, and in crop mode has the canvas
  /// write a crop operation in progress as its own step. Returns false, doing
  /// nothing, when the binding shows another image.
  ///
  /// Each of those writes is a step of the document's history; a window that
  /// registers each write with its `UndoManager` gets them in the action's
  /// undo group, as AppKit groups the registrations of one event.
  private func beginAction(on document: Binding<ImageEditorDocument>) -> Bool {
    guard document.wrappedValue.source == source else {
      return false
    }
    flush(document)
    endComparing()
    applyPendingCrop()
    return true
  }

  /// Writes the live value, if any, as its own step. This ends the operation
  /// in progress: its control's later previews and its end write nothing.
  private func flush(_ document: Binding<ImageEditorDocument>) {
    guard openOperation != nil else {
      return
    }
    endOpenOperation()
    write(document)
  }

  /// Writes the live value, then `change`, to the binding as one write, which
  /// ends the operation in progress. Nothing is written when the binding shows
  /// another image or the edit stays the same.
  private func write(
    _ document: Binding<ImageEditorDocument>,
    _ change: (inout ImageEditorDocument) -> Void = { _ in }
  ) {
    let current = document.wrappedValue
    guard current.source == source else {
      return
    }
    openOperation = nil
    let next = updateSession { $0.document(after: current, change: change) }
    if let next {
      assign(next, to: document)
    }
  }

  /// Writes `edit` as a step of its own, dropping the live value. Nothing is
  /// written when the binding shows another image or already has the edit.
  private func reset(_ document: Binding<ImageEditorDocument>, to edit: PhotoEdit) {
    let current = document.wrappedValue
    guard current.source == source else {
      return
    }
    openOperation = nil
    let next = updateSession { $0.document(afterResetTo: edit, of: current) }
    if let next {
      assign(next, to: document)
    }
  }

  private func writeCanvasChange(
    _ changed: ImageEditorDocument,
    to document: Binding<ImageEditorDocument>
  ) {
    let current = document.wrappedValue
    guard current.source == source, changed.source == source else {
      return
    }
    let next = updateSession { $0.document(afterCanvasChange: changed, over: current) }
    if let next {
      assign(next, to: document)
    }
  }

  /// Assigns a document the editor wrote. Its edit is remembered first, so the
  /// change it causes is not taken for an outside change.
  private func assign(_ next: ImageEditorDocument, to document: Binding<ImageEditorDocument>) {
    lastWrittenEdit = next.edit
    generation += 1
    document.wrappedValue = next
    updateSwitches { $0.follow(next.edit) }
  }

  /// Drops the live value without writing it, which ends the operation in
  /// progress. A gray point solved meanwhile is stale even when nothing was
  /// live: the document or the editor changed under it.
  private func dropLiveValue() {
    endOpenOperation()
    generation += 1
    updateSession { $0.discardLiveEdit() }
  }

  /// Ends the operation in progress before its control ends it.
  private func endOpenOperation() {
    if let openOperation {
      endedOperation = openOperation
      self.openOperation = nil
    }
  }

  /// Ends Show Original, from the toggle or a held M: an edit shows the edit.
  private func endComparing() {
    setComparing(false)
    setHoldingOriginal(false)
  }

  /// Changes the session, assigning it only when it changed.
  private func updateSession<Value>(_ change: (inout EditorSession) -> Value) -> Value {
    var session = self.session
    let result = change(&session)
    if session != self.session {
      self.session = session
    }
    return result
  }

  private func updateSwitches(_ change: (inout AdjustmentSection.Switches) -> Void) {
    var switches = self.switches
    change(&switches)
    if switches != self.switches {
      self.switches = switches
    }
  }

  /// Changes the crop panel's state, assigning it only when it changed: the
  /// canvas reports its guide on every step of a drag.
  private func updateCrop(_ change: (inout CropControls) -> Void) {
    var crop = self.crop
    change(&crop)
    if crop != self.crop {
      self.crop = crop
    }
  }
}

extension QuarterTurn {

  /// The turn after one more quarter turn in `direction` on screen. The
  /// canvas turns its crop with internal helpers, so the editor turns a crop
  /// it writes itself through the public cases.
  func turned(_ direction: PhotoEditorModel.RotationDirection) -> QuarterTurn {
    switch direction {
    case .counterclockwise:
      switch self {
      case .zero:
        .counterclockwise90
      case .counterclockwise90:
        .counterclockwise180
      case .counterclockwise180:
        .counterclockwise270
      case .counterclockwise270:
        .zero
      }
    case .clockwise:
      switch self {
      case .zero:
        .counterclockwise270
      case .counterclockwise90:
        .zero
      case .counterclockwise180:
        .counterclockwise90
      case .counterclockwise270:
        .counterclockwise180
      }
    }
  }
}
