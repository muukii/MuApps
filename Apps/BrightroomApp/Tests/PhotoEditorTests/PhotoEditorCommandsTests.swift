import AppKit
import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import Metal
import Observation
import SwiftUI
import Testing

@testable import PhotoEditor

/// What the editor publishes for `PhotoEditorCommands`: each item's enabled
/// and checked state against the editor's own controls, the titles of the
/// show and hide items, and the writes its actions make. Then, in a window that is never ordered on screen, a reader
/// of the scene's focused values beside the editor, as the commands read
/// them: it finds the editor whatever has focus, follows it, drives it, and
/// loses it when the editor goes. Keys and clicks go to the window
/// in-process; nothing is posted to the system.
@MainActor
@Suite(
  .serialized,
  .enabled(if: MTLCreateSystemDefaultDevice() != nil),
  .enabled(if: hasActiveDisplay(), "The inspector's animation needs a display that can draw")
)
struct PhotoEditorCommandsTests {

  typealias Editor = PhotoEditorCommands.Editor
  typealias Recorder = PhotoEditorWindowTests.CanvasCommandRecorder

  private static let preset = FilterFeature(
    name: "Warm",
    id: "warm",
    effects: [AnyImageEffect(BrightnessFeature(value: 0.1))]
  )

  /// One group of one preset, so the editor shows its filter strip.
  private static var filterGroups: [FilterGroup] {
    [FilterGroup(title: "C", name: "Color", color: .gray, filters: [preset])]
  }

  /// A feature without values, over the whole image.
  private static var plain: ImageEditorFeature {
    Fixtures.plain
  }

  /// `plain` with an exposure and the preset.
  private static var edited: ImageEditorFeature {
    var feature = plain
    feature.effects.exposure = ExposureFeature(ev: 0.5)
    feature.effects.preset = preset
    return feature
  }

  /// A window's document of `feature`, the model of an editor that opens it,
  /// and the actions the editor's commands take on it.
  private func makeEditor(
    _ feature: ImageEditorFeature = Self.plain
  ) throws -> (host: PhotoEditorModelTests.Host, model: PhotoEditorModel, actions: Editor.Actions) {
    let host = PhotoEditorModelTests.Host(try Fixtures.makeDocument(feature: feature))
    let model = PhotoEditorModel(documentAtStart: host.document, analyze: { _ in nil })
    return (host, model, Editor.Actions(model: model, document: host.binding))
  }

  // MARK: - The published value

  @Test func `Each item is enabled when its control in the editor is`() throws {
    // Without an edit the Image menu is disabled but for White Balance
    // Selector, and Show Original and White Balance Selector are enabled once
    // the image has loaded.
    let (plainHost, plainModel, plainActions) = try makeEditor()
    let unloaded = Editor(actions: plainActions, document: plainHost.document, isLoaded: false, hasFilters: true)
    let loaded = Editor(actions: plainActions, document: plainHost.document, isLoaded: true, hasFilters: true)
    #expect(unloaded.canShowOriginal == false)
    #expect(loaded.canShowOriginal)
    #expect(unloaded.canSampleGrayPoint == false)
    #expect(loaded.canSampleGrayPoint)
    for editor in [unloaded, loaded] {
      #expect(editor.canRevert == false)
      #expect(editor.canResetAdjustments == false)
      #expect(editor.resettableSections.isEmpty)
      #expect(editor.canResetSection == false)
      #expect(editor.canRemoveFilter == false)
    }

    // A slider's live value counts for Revert and Reset, and for its
    // section's reset, as the toolbar and the inspector count it.
    plainModel.preview(.slider(.exposure, 40), in: plainHost.binding)
    let dragging = Editor(actions: plainActions, document: plainHost.document, isLoaded: true, hasFilters: true)
    #expect(dragging.canRevert)
    #expect(dragging.canResetAdjustments)
    #expect(dragging.resettableSections == [.light])
    #expect(dragging.canResetSection)
    #expect(dragging.canRemoveFilter == false)

    // Brightness, which no section has, enables Reset Adjustments but not
    // Reset Section, which would open onto no item.
    var brightness = Self.plain
    brightness.effects.brightness = BrightnessFeature(value: 0.1)
    let (brightnessHost, _, brightnessActions) = try makeEditor(brightness)
    let brightnessOnly = Editor(actions: brightnessActions, document: brightnessHost.document, isLoaded: true, hasFilters: true)
    #expect(brightnessOnly.canResetAdjustments)
    #expect(brightnessOnly.canResetSection == false)

    let (host, model, actions) = try makeEditor(Self.edited)
    let editedLoaded = Editor(actions: actions, document: host.document, isLoaded: true, hasFilters: true)
    #expect(editedLoaded.canRevert)
    #expect(editedLoaded.canResetAdjustments)
    // The preset belongs to no section.
    #expect(editedLoaded.resettableSections == [.light])
    #expect(editedLoaded.canRemoveFilter)

    // Each matches its twin: Revert to Original in the toolbar, Reset and
    // Reset Section's items in the inspector's footer, and Remove Filter in
    // the More menu.
    for isLoaded in [false, true] {
      let editor = Editor(actions: actions, document: host.document, isLoaded: isLoaded, hasFilters: true)
      #expect(editor.canRevert == model.canRevert(host.document, isLoaded: isLoaded))
      #expect(editor.canResetAdjustments == (isLoaded && model.canResetAdjustments(in: host.document)))
      #expect(editor.canResetSection == (isLoaded && model.canResetAnySection(in: host.document)))
      for section in AdjustmentSection.allCases {
        #expect(editor.canReset(section) == (isLoaded && model.canReset(section, in: host.document)))
      }
      #expect(editor.canRemoveFilter == model.canRemoveFilter(host.document, isLoaded: isLoaded))
    }
  }

  @Test func `Zoom In is enabled below the largest zoom, Zoom Out and Zoom to Fit above the fit`() throws {
    let (host, model, actions) = try makeEditor()
    func editor() -> Editor {
      Editor(actions: actions, document: host.document, isLoaded: true, hasFilters: true)
    }

    // Before the canvas reports its zoom, as the toolbar's buttons wait.
    #expect(editor().canZoomIn == false)
    #expect(editor().canZoomOut == false)

    model.canvasDidReportZoom(.init(scale: 1, fitScale: 1, maximumScale: 8, displayScale: 2))
    #expect(editor().canZoomIn)
    #expect(editor().canZoomOut == false)

    model.canvasDidReportZoom(.init(scale: 2, fitScale: 1, maximumScale: 8, displayScale: 2))
    #expect(editor().canZoomIn)
    #expect(editor().canZoomOut)

    model.canvasDidReportZoom(.init(scale: 8, fitScale: 1, maximumScale: 8, displayScale: 2))
    #expect(editor().canZoomIn == false)
    #expect(editor().canZoomOut)
  }

  @Test func `Show Original's checkmark follows the original, the show and hide items say what they do and do it, and none writes`() throws {
    let (host, model, actions) = try makeEditor()
    func editor() -> Editor {
      Editor(actions: actions, document: host.document, isLoaded: true, hasFilters: true)
    }
    #expect(editor().showsOriginal == false)
    #expect(editor().isHistogramVisible)
    #expect(editor().hasFilters)
    #expect(editor().isFilterStripVisible)

    actions.setComparing(true)
    #expect(model.isComparing)
    #expect(editor().showsOriginal)
    actions.setComparing(false)
    #expect(editor().showsOriginal == false)

    // Holding M shows the original, so the item shows it on.
    model.setHoldingOriginal(true)
    #expect(editor().showsOriginal)
    model.setHoldingOriginal(false)

    // While the histogram shows, its item reads Hide Histogram and hides it;
    // then it reads Show Histogram and shows it.
    #expect(PhotoEditorCommands.histogramItemTitle(isVisible: editor().isHistogramVisible) == "Hide Histogram")
    editor().toggleHistogram()
    #expect(model.isHistogramVisible == false)
    #expect(PhotoEditorCommands.histogramItemTitle(isVisible: editor().isHistogramVisible) == "Show Histogram")
    editor().toggleHistogram()
    #expect(model.isHistogramVisible)

    // An item does what its title said, although the histogram was hidden
    // from elsewhere, such as More, after the menu bar read it.
    let read = editor()
    model.setHistogramVisible(false)
    read.toggleHistogram()
    #expect(model.isHistogramVisible == false)

    #expect(PhotoEditorCommands.filterStripItemTitle(isVisible: editor().isFilterStripVisible) == "Hide Filters")
    editor().toggleFilterStrip()
    #expect(model.isFilterStripVisible == false)
    #expect(PhotoEditorCommands.filterStripItemTitle(isVisible: editor().isFilterStripVisible) == "Show Filters")
    editor().toggleFilterStrip()
    #expect(model.isFilterStripVisible)
    #expect(host.writes == 0)

    // Without presets there is no strip: the item reads Show Filters and is
    // disabled.
    let (bareHost, _, bareActions) = try makeEditor()
    let bare = Editor(actions: bareActions, document: bareHost.document, isLoaded: true, hasFilters: false)
    #expect(bare.hasFilters == false)
    #expect(bare.isFilterStripVisible == false)
    #expect(PhotoEditorCommands.filterStripItemTitle(isVisible: bare.isFilterStripVisible) == "Show Filters")
  }

  @Test func `White Balance Selector turns the eyedropper on and off, and Reset Section resets one section, as the inspector's do`() throws {
    let (host, model, actions) = try makeEditor(Self.edited)
    func editor() -> Editor {
      Editor(actions: actions, document: host.document, isLoaded: true, hasFilters: true)
    }

    // The selector ends Show Original as it starts, and shows the item on
    // until it is turned off; neither writes.
    actions.setComparing(true)
    actions.setGrayPointSampling(true)
    #expect(model.grayPointSampling == .waiting)
    #expect(model.isComparing == false)
    #expect(editor().isSamplingGrayPoint)
    actions.setGrayPointSampling(false)
    #expect(model.grayPointSampling == .off)
    #expect(editor().isSamplingGrayPoint == false)
    #expect(host.writes == 0)

    // Light's item removes Light's values in one write, and keeps the preset.
    #expect(editor().canReset(.light))
    actions.resetSection(.light)
    #expect(host.writes == 1)
    #expect(host.document.feature.effects.exposure == nil)
    #expect(host.document.feature.effects.preset == Self.preset)
    #expect(editor().canReset(.light) == false)
  }

  @Test func `The Image menu's actions write as the editor's controls do`() throws {
    let (host, model, actions) = try makeEditor(Self.edited)

    actions.removeFilter()
    #expect(host.writes == 1)
    #expect(host.document.feature.effects.preset == nil)
    #expect(host.document.feature.effects.exposure == ExposureFeature(ev: 0.5))

    actions.resetAdjustments()
    #expect(host.writes == 2)
    #expect(host.document.feature == Self.plain)

    // Nothing left to remove or reset writes nothing.
    actions.removeFilter()
    actions.resetAdjustments()
    #expect(host.writes == 2)

    model.commit(.slider(.contrast, 30), to: host.binding)
    actions.revertToOriginal()
    #expect(host.writes == 4)
    #expect(host.document.feature == Self.plain)

    // A slider's live value is written as its own step first, as it is
    // before the toolbar's Revert.
    model.preview(.slider(.exposure, 40), in: host.binding)
    actions.revertToOriginal()
    #expect(host.writes == 6)
    #expect(host.document.feature == Self.plain)
    var undone = host.document
    undone.undo()
    #expect(undone.feature.effects.exposure != nil)
  }

  @Test func `The actions write through the binding of the editor's latest update`() throws {
    let (host, _, actions) = try makeEditor(Self.edited)
    // The window binds the editor to another document of the same image, and
    // the editor's next update hands the actions that binding.
    let other = PhotoEditorModelTests.Host(host.document)
    actions.document = other.binding

    actions.removeFilter()
    #expect(host.writes == 0)
    #expect(other.writes == 1)
    #expect(other.document.feature.effects.preset == nil)
  }

  // MARK: - In a window

  /// Reads the scene's focused editor, as `PhotoEditorCommands` does, and
  /// counts its own updates.
  struct FocusedEditorReader: View {

    @MainActor
    final class Box {
      private(set) var editor: Editor?
      private(set) var updates = 0

      func read(_ editor: Editor?) {
        self.editor = editor
        updates += 1
      }
    }

    @FocusedValue(\.photoEditor) private var editor
    let box: Box

    var body: some View {
      let _ = box.read(editor)

      Color.clear
    }
  }

  /// Whether the window shows the editor, as it stops doing when it closes
  /// the image.
  @MainActor
  @Observable
  final class Presence {
    var showsEditor = true
  }

  /// The editor as the window's root view, with the reader beside it in the
  /// same scene.
  struct CommandsHost: View {
    let host: PhotoEditorWindowTests.Host
    let loader: PreviewSourceLoader
    let model: PhotoEditorModel
    let canvasCommands: CanvasCommands?
    let presence: Presence
    let reader: FocusedEditorReader.Box

    var body: some View {
      ZStack {
        if presence.showsEditor {
          PhotoEditorContent(
            document: host.binding,
            previewSourceLoader: loader,
            filterGroups: PhotoEditorCommandsTests.filterGroups,
            model: model,
            areAnimationsEnabled: false,
            canvasCommands: canvasCommands
          )
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background {
        FocusedEditorReader(box: reader)
      }
    }
  }

  /// The editor and the reader hosted in a 1200 × 800 window.
  @MainActor
  final class Mounted: WindowFixture {

    let host: PhotoEditorWindowTests.Host
    let loader: PreviewSourceLoader
    let model: PhotoEditorModel
    let presence = Presence()
    let reader = FocusedEditorReader.Box()
    let window: NSWindow
    let hostingView: NSView

    /// With `receivesClicks`, the window is ordered in far off every screen,
    /// so SwiftUI handles clicks in it. `canvasCommands` are the model's zoom
    /// commands; nil sends them to the canvas.
    init(
      _ document: ImageEditorDocument,
      loader: PreviewSourceLoader,
      receivesClicks: Bool = false,
      canvasCommands: CanvasCommands? = nil
    ) {
      host = PhotoEditorWindowTests.Host(document)
      self.loader = loader
      model = PhotoEditorModel(documentAtStart: document, analyze: { _ in nil })
      let hostingView = NSHostingView(
        rootView: CommandsHost(
          host: host,
          loader: loader,
          model: model,
          canvasCommands: canvasCommands,
          presence: presence,
          reader: reader
        )
      )
      hostingView.sceneBridgingOptions = [.title, .toolbars]
      self.hostingView = hostingView
      window = Self.makeWindow(
        showing: hostingView,
        size: CGSize(width: 1200, height: 800),
        receivesClicks: receivesClicks
      )
    }

    /// The editor as the reader last read it.
    var editor: Editor? {
      reader.editor
    }
  }

  private static func document() throws -> ImageEditorDocument {
    ImageEditorDocument(
      source: SourceImage(cgImage: try Fixtures.makeCGImage(width: 400, height: 200))
    )
  }

  /// The editor over a document whose image has already loaded.
  private static func mountLoaded(
    receivesClicks: Bool = false,
    canvasCommands: CanvasCommands? = nil
  ) async throws -> Mounted {
    let document = try document()
    let loader = PreviewSourceLoader(source: document.source)
    await loader.load()
    try #require(loader.previewSource != nil, "The image did not load")
    return Mounted(document, loader: loader, receivesClicks: receivesClicks, canvasCommands: canvasCommands)
  }

  @Test func `The scene's focused values hold the editor, and its actions drive the editor`() async throws {
    let recorder = Recorder()
    let mounted = try await Self.mountLoaded(canvasCommands: recorder.canvasCommands)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()

    // Nothing in the window has focus, so the value is the scene's rather
    // than a focused view's.
    try await mounted.wait(
      until: { mounted.editor?.canZoomIn == true },
      "The reader did not find the editor once the canvas reported its zoom"
    )
    let editor = try #require(mounted.editor)
    #expect(editor.actions.model === mounted.model)
    #expect(editor.canZoomOut == false)
    #expect(editor.canShowOriginal)
    #expect(editor.canRevert == false)
    #expect(editor.isHistogramVisible)
    #expect(editor.isFilterStripVisible)
    // The canvas reports a new fit while the inspector animates in; after
    // that, only the zooms reported below change it.
    try await mounted.settleInspector()
    let fit = try #require(mounted.model.zoom)

    // Zoom In asks the canvas to zoom, and the items follow the zoom the
    // canvas then reports.
    editor.actions.zoomIn()
    #expect(recorder.commands == [.zoomIn])
    mounted.model.canvasDidReportZoom(
      .init(scale: fit.fitScale * 2, fitScale: fit.fitScale, maximumScale: fit.maximumScale, displayScale: fit.displayScale)
    )
    try await mounted.wait(
      until: { mounted.editor?.canZoomOut == true },
      "Zoom Out and Zoom to Fit did not follow the zoom"
    )

    try #require(mounted.editor).actions.zoomToFit()
    #expect(recorder.commands == [.zoomIn, .zoomToFit])
    mounted.model.canvasDidReportZoom(fit)
    try await mounted.wait(
      until: { mounted.editor?.canZoomOut == false },
      "Zoom Out and Zoom to Fit did not follow the fit"
    )

    // Hide Histogram hides it, and the item then reads Show Histogram.
    try #require(mounted.editor).toggleHistogram()
    #expect(mounted.model.isHistogramVisible == false)
    try await mounted.wait(
      until: { mounted.editor?.isHistogramVisible == false },
      "The histogram's item did not follow the histogram"
    )

    // The window's own change, as an undo would make it.
    mounted.host.document.feature.effects.exposure = ExposureFeature(ev: 0.5)
    try await mounted.wait(
      until: { mounted.editor?.canRevert == true },
      "Revert to Original did not follow the window's change"
    )
    try #require(mounted.editor).actions.revertToOriginal()
    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.feature.effects.exposure == nil)
    try await mounted.wait(
      until: { mounted.editor?.canRevert == false },
      "Revert to Original did not follow the revert"
    )
  }

  @Test func `The editor stays in the scene's focused values while the filter strip has focus`() async throws {
    let mounted = try await Self.mountLoaded(receivesClicks: true)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear"
    )
    let strip = try #require(mounted.filterStrip)

    // A click on the preset's tile, after the end padding, Original and the
    // group's tile, selects it and gives the strip the keyboard.
    let frame = strip.convert(strip.bounds, to: nil)
    try mounted.click(at: CGPoint(x: frame.minX + 12 + PhotoEditorWindowTests.presetStart(0) + 30, y: frame.midY))
    try await mounted.wait(
      until: { mounted.host.writes == 1 },
      "The click did not select the preset"
    )
    try await mounted.wait(
      until: { mounted.editor?.canRemoveFilter == true },
      "Remove Filter did not follow the preset"
    )

    try #require(mounted.editor).actions.removeFilter()
    #expect(mounted.host.writes == 2)
    #expect(mounted.host.document.feature.effects.preset == nil)
    try await mounted.wait(
      until: { mounted.editor?.canRemoveFilter == false },
      "Remove Filter did not follow the removal"
    )

    // The strip kept the keyboard: the arrow selects the preset again.
    try mounted.press(.rightArrow)
    try await mounted.wait(
      until: { mounted.host.writes == 3 },
      "The arrow did not select the preset"
    )
    try await mounted.wait(
      until: { mounted.editor?.canRemoveFilter == true },
      "Remove Filter did not follow the arrow's preset"
    )
  }

  @Test func `The editor stays in the scene's focused values while a slider in the inspector has focus`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    try #require(mounted.window.makeFirstResponder(exposure))
    try await mounted.wait(
      until: { mounted.editor != nil },
      "The reader did not find the editor while the slider had focus"
    )

    // An edit while the slider has focus: Reset Adjustments follows it and
    // acts, and the slider keeps the keyboard.
    mounted.model.commit(.slider(.exposure, 40), to: mounted.host.binding)
    try await mounted.wait(
      until: { mounted.editor?.canResetAdjustments == true },
      "Reset Adjustments did not follow the edit"
    )
    try #require(mounted.editor).actions.resetAdjustments()
    #expect(mounted.host.writes == 2)
    #expect(mounted.host.document.feature.effects.exposure == nil)
    try await mounted.wait(
      until: { mounted.editor?.canResetAdjustments == false },
      "Reset Adjustments did not follow the reset"
    )
    #expect(mounted.window.firstResponder === exposure)
  }

  @Test func `The editor stays in the scene's focused values while the photo has the keyboard`() async throws {
    let mounted = try await Self.mountLoaded(receivesClicks: true)
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.editor?.canZoomIn == true },
      "The reader did not find the editor"
    )

    // Zoomed in, a click on the photo gives it the keyboard. Unanimated, the
    // zoom reaches the model before the command returns.
    try #require(mounted.editor).actions.zoomIn()
    #expect(mounted.model.zoom?.isFitted == false)
    try mounted.click(at: canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil))
    try await mounted.wait(
      until: { mounted.window.firstResponder === canvas },
      "A click on the zoomed photo did not give it the keyboard"
    )

    // An edit while the photo has the keyboard: Reset Adjustments follows it.
    mounted.model.commit(.slider(.exposure, 40), to: mounted.host.binding)
    try await mounted.wait(
      until: { mounted.editor?.canResetAdjustments == true },
      "Reset Adjustments did not follow the edit while the photo had the keyboard"
    )

    // Zoom to Fit acts on the photo, the zoom items follow the fit, and the
    // photo keeps the keyboard.
    try #require(mounted.editor).actions.zoomToFit()
    #expect(mounted.model.zoom?.isFitted == true)
    try await mounted.wait(
      until: { mounted.editor?.canZoomOut == false },
      "Zoom Out and Zoom to Fit did not follow the fit while the photo had the keyboard"
    )
    #expect(mounted.window.firstResponder === canvas)
    #expect(mounted.host.writes == 1)
  }

  @Test func `Image > Reset Section is enabled exactly when the inspector's footer menu is`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    _ = try await mounted.slider("image-editor.adjust.exposure")
    // SwiftUI backs the footer's menu with the inspector's only
    // `NSPopUpButton`.
    let footerMenu = try #require(Mounted.all(NSPopUpButton.self, in: mounted.hostingView).first)
    func agree(_ isEnabled: Bool) -> Bool {
      footerMenu.isEnabled == isEnabled && mounted.editor?.canResetSection == isEnabled
    }
    try await mounted.wait(until: { agree(false) }, "Something is enabled with nothing to reset")

    // A value still being dragged.
    mounted.model.preview(.slider(.exposure, 40), in: mounted.host.binding)
    try await mounted.wait(until: { agree(true) }, "The two disagree during a drag")

    // Only kept values, in a section switched off.
    mounted.model.commit(.slider(.exposure, 40), to: mounted.host.binding)
    mounted.model.setSection(.light, isOn: false, in: mounted.host.binding)
    try await mounted.wait(
      until: { mounted.model.switchState(of: .light, in: mounted.host.document) == .off },
      "Light is not switched off"
    )
    try await mounted.wait(until: { agree(true) }, "The two disagree over kept values")

    try #require(mounted.editor).actions.resetAdjustments()
    try await mounted.wait(until: { agree(false) }, "The two disagree after the reset")
  }

  @Test func `The editor leaves the scene's focused values once the window stops showing it`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.editor != nil },
      "The reader did not find the editor"
    )

    mounted.presence.showsEditor = false
    try await mounted.wait(
      until: { mounted.editor == nil },
      "The editor stayed in the focused values after the window stopped showing it"
    )
    #expect(mounted.host.writes == 0)
  }

  /// `NSSplitViewController.toggleInspector(_:)` is AppKit's action for a
  /// split view's inspector; it reaches the inspector from a view inside
  /// the editor through the responder chain.
  @Test func `AppKit's inspector toggle hides and shows the adjustments and writes nothing`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    let toggleInspector = #selector(NSSplitViewController.toggleInspector(_:))
    let splitViewController = try #require(
      sequence(first: exposure as NSResponder, next: \.nextResponder)
        .first { $0.responds(to: toggleInspector) } as? NSSplitViewController,
      "No split view controller above the inspector takes the toggle"
    )
    // The inspector animates in as the editor opens; a toggle during that
    // animation is undone by it.
    try await mounted.settleInspector()
    #expect(mounted.model.selectedTool == .adjust)

    splitViewController.toggleInspector(nil)
    try await mounted.wait(
      until: { mounted.model.selectedTool == nil },
      "The toggle did not hide the adjustments"
    )
    try await mounted.settleInspector()
    #expect(mounted.model.selectedTool == nil)

    splitViewController.toggleInspector(nil)
    try await mounted.wait(
      until: { mounted.model.selectedTool == .adjust },
      "The toggle did not show the adjustments"
    )
    try await mounted.settleInspector()
    #expect(mounted.model.selectedTool == .adjust)
    #expect(mounted.host.writes == 0)
  }

  @Test func `Until the image loads the zoom items are off, and the window leaves the zoom keys to them`() async throws {
    let recorder = Recorder()
    let document = try Self.document()
    let loader = PreviewSourceLoader(source: document.source)
    let mounted = Mounted(document, loader: loader, canvasCommands: recorder.canvasCommands)
    defer { mounted.close() }

    // The editor starts the loader as it first lays out. The load publishes
    // its result on the main actor, which the test holds until it waits.
    mounted.hostingView.layoutSubtreeIfNeeded()
    try #require(loader.previewSource == nil, "The image loaded before the editor first laid out")
    let loading = try #require(mounted.editor, "The reader did not find the loading editor")
    #expect(loading.canZoomIn == false)
    #expect(loading.canZoomOut == false)
    #expect(loading.canShowOriginal == false)
    #expect(loading.isHistogramVisible)
    #expect(try mounted.pressKeyEquivalent("=", modifiers: .command, keyCode: 24) == false)
    #expect(try mounted.pressKeyEquivalent("0", modifiers: .command, keyCode: 29) == false)
    #expect(recorder.commands.isEmpty)

    // Once the item is on, the window takes its key, so the menu bar never
    // runs it a second time.
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.editor?.canZoomIn == true },
      "Zoom In did not follow the load"
    )
    #expect(try mounted.pressKeyEquivalent("+", modifiers: [.command, .shift], keyCode: 24))
    #expect(recorder.commands == [.zoomIn])
    #expect(mounted.host.writes == 0)
  }

  @Test func `A slider drag updates the scene's focused editor only when an item changes`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.editor?.canZoomIn == true },
      "The reader did not find the editor"
    )
    try await mounted.settle()

    // The first step enables Revert to Original and Reset Adjustments.
    mounted.model.preview(.slider(.exposure, 10), in: mounted.host.binding)
    try await mounted.wait(
      until: { mounted.editor?.canRevert == true && mounted.editor?.canResetAdjustments == true },
      "Revert and Reset did not follow the drag"
    )
    try await mounted.settle()
    let updates = mounted.reader.updates

    for value in stride(from: 20.0, through: 60, by: 10) {
      mounted.model.preview(.slider(.exposure, value), in: mounted.host.binding)
      try await mounted.settle()
    }
    #expect(mounted.reader.updates == updates, "Steps that changed no item updated the reader.")
    #expect(mounted.host.writes == 0)
  }
}
