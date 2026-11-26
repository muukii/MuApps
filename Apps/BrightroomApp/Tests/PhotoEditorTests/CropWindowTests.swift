import AppKit
import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import Metal
import SwiftUI
import Testing

@testable import PhotoEditor

/// Crop mode in a window that is never ordered on screen: the editor as the
/// window's root view, with a reader of the scene's focused editor beside
/// it, as the menu bar reads it. The canvas does not animate. Keys and clicks
/// go to the window in-process; nothing is posted to the system.
///
/// Fake canvas commands record what the editor asks of the canvas where the
/// canvas's answer is Brightroom's to test. Two tests drive the real canvas:
/// the crop panel follows it, and Command-Z meets an image move still
/// settling under the test window's own `UndoManager`.
@MainActor
@Suite(
  .serialized,
  .enabled(if: MTLCreateSystemDefaultDevice() != nil),
  .enabled(if: hasActiveDisplay(), "The inspector's animation needs a display that can draw")
)
struct CropWindowTests {

  typealias Host = PhotoEditorWindowTests.Host
  typealias Recorder = PhotoEditorWindowTests.CanvasCommandRecorder
  typealias Reader = PhotoEditorCommandsTests.FocusedEditorReader

  /// The editor as the window's root view, with the reader beside it in the
  /// same scene.
  struct EditorHost: View {
    let host: Host
    let loader: PreviewSourceLoader
    let model: PhotoEditorModel
    let canvasCommands: CanvasCommands?
    let reader: Reader.Box
    let editsText: Bool

    var body: some View {
      PhotoEditorContent(
        document: host.binding,
        previewSourceLoader: loader,
        filterGroups: PhotoEditorWindowTests.filterGroups,
        model: model,
        areAnimationsEnabled: false,
        canvasCommands: canvasCommands
      )
      .background {
        Reader(box: reader)

        if editsText {
          TextEditingView()
            .frame(width: 100, height: 20)
        }
      }
    }
  }

  /// A text view in the editor's window, for keys while text is being
  /// edited. SwiftUI hosts it: a hosting view takes no subview of its own.
  struct TextEditingView: NSViewRepresentable {

    func makeNSView(context: Context) -> NSTextView {
      NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
    }

    func updateNSView(_ view: NSTextView, context: Context) {}
  }

  /// The editor and the reader hosted in a 1200 × 800 window.
  @MainActor
  final class Mounted: WindowFixture {

    let host: Host
    let loader: PreviewSourceLoader
    let model: PhotoEditorModel
    let reader = Reader.Box()
    let window: NSWindow
    let hostingView: NSView

    /// - Parameters:
    ///   - receivesClicks: Orders the window in far off every screen, so
    ///     SwiftUI handles clicks in it.
    ///   - reportsKey: The window reports itself key, as the key monitors
    ///     require.
    ///   - editsText: Hosts a text view beside the editor (`textView`).
    ///   - canvasCommands: The model's zoom and crop commands; nil sends
    ///     them to the canvas.
    init(
      _ document: ImageEditorDocument,
      loader: PreviewSourceLoader,
      receivesClicks: Bool = false,
      reportsKey: Bool = false,
      editsText: Bool = false,
      canvasCommands: CanvasCommands? = nil,
      analyze: @escaping @Sendable (PhotoEditorModel.AnalysisRequest) async -> PhotoEditorModel.AnalysisResult? = {
        _ in nil
      }
    ) {
      host = Host(document)
      self.loader = loader
      model = PhotoEditorModel(documentAtStart: document, analyze: analyze)
      let hostingView = NSHostingView(
        rootView: EditorHost(
          host: host,
          loader: loader,
          model: model,
          canvasCommands: canvasCommands,
          reader: reader,
          editsText: editsText
        )
      )
      // The window takes the editor's toolbar items.
      hostingView.sceneBridgingOptions = [.title, .toolbars]
      self.hostingView = hostingView
      window = Self.makeWindow(
        showing: hostingView,
        size: CGSize(width: 1200, height: 800),
        receivesClicks: receivesClicks,
        reportsKey: reportsKey
      )
    }

    /// The editor as the menu bar reads it.
    var editor: PhotoEditorCommands.Editor? {
      reader.editor
    }

    var holdKeyMonitor: HoldKeyMonitor.EventView? {
      Self.all(HoldKeyMonitor.EventView.self, in: hostingView).first
    }

    var cropKeyMonitor: KeyPressMonitor.EventView? {
      Self.all(KeyPressMonitor.EventView.self, in: hostingView).first
    }

    var undoKeyMonitor: UndoKeyMonitor.EventView? {
      Self.all(UndoKeyMonitor.EventView.self, in: hostingView).first
    }

    /// The text view `editsText` hosts.
    var textView: NSTextView? {
      Self.all(NSTextView.self, in: hostingView).first
    }

    /// The scroll view of the adjustments: the inspector's that holds their
    /// exposure slider.
    var adjustmentsScrollView: NSScrollView? {
      guard let exposure = sliders["image-editor.adjust.exposure"] else {
        return nil
      }
      return inspectorViews(NSScrollView.self).first { exposure.isDescendant(of: $0) }
    }

    /// The toolbar's Zoom Out and Zoom In, the toolbar's only borderless
    /// buttons: SwiftUI backs those with `NSButton`s and draws the others
    /// itself.
    var zoomButtons: (zoomOut: NSButton, zoomIn: NSButton)? {
      let buttons = (window.toolbar?.items ?? [])
        .compactMap(\.view)
        .flatMap { Self.all(NSButton.self, in: $0) }
        .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
      guard buttons.count == 2 else {
        return nil
      }
      return (buttons[0], buttons[1])
    }

    /// The views of `type` in the inspector, the column beside the image.
    func inspectorViews<View: NSView>(_ type: View.Type) -> [View] {
      Self.all(type, in: hostingView).filter { $0.convert($0.bounds, to: nil).minX >= 800 }
    }

    /// The crop panel's straighten slider, once the inspector shows it.
    var straightenSlider: AdjustmentSlider.Control? {
      sliders["image-editor.crop.straighten"]
    }

    /// Whether the inspector shows the adjustments: their exposure slider.
    var showsAdjustments: Bool {
      sliders["image-editor.adjust.exposure"] != nil
    }

    /// Enters crop mode as the toolbar's Crop does, and waits until the
    /// inspector shows the crop panel.
    ///
    /// A test that left crop mode waits for the inspector to show the
    /// adjustments again first (`waitForAdjustments()`), as a person's next
    /// key or click comes after the window has updated: entering again
    /// before the window updated for the leave was seen to leave the hidden
    /// buttons' keys unanswered afterwards.
    func enterCrop(sourceLocation: SourceLocation = #_sourceLocation) async throws {
      model.enterCrop(in: host.binding)
      try await wait(
        until: { straightenSlider != nil && showsAdjustments == false },
        "The inspector does not show the crop panel",
        sourceLocation: sourceLocation
      )
    }

    /// Waits until the inspector shows the adjustments, after crop mode.
    func waitForAdjustments(sourceLocation: SourceLocation = #_sourceLocation) async throws {
      try await wait(
        until: { showsAdjustments && straightenSlider == nil },
        "The inspector does not show the adjustments",
        sourceLocation: sourceLocation
      )
    }
  }

  /// The pixel size of the documents' image.
  private static let imageSize = CGSize(width: 400, height: 200)

  /// A document of a new 400 × 200 image, with `change` made to its
  /// feature.
  private static func document(
    _ change: (inout ImageEditorFeature) -> Void = { _ in }
  ) throws -> ImageEditorDocument {
    var document = ImageEditorDocument(
      source: SourceImage(cgImage: try Fixtures.makeCGImage(width: Int(imageSize.width), height: Int(imageSize.height)))
    )
    change(&document.feature)
    return document
  }

  /// The editor over a document whose image has already loaded.
  private static func mountLoaded(
    receivesClicks: Bool = false,
    reportsKey: Bool = false,
    editsText: Bool = false,
    canvasCommands: CanvasCommands? = nil,
    analyze: @escaping @Sendable (PhotoEditorModel.AnalysisRequest) async -> PhotoEditorModel.AnalysisResult? = {
      _ in nil
    },
    editing change: (inout ImageEditorFeature) -> Void = { _ in }
  ) async throws -> Mounted {
    let document = try document(change)
    let loader = PreviewSourceLoader(source: document.source)
    await loader.load()
    try #require(loader.previewSource != nil, "The image did not load")
    return Mounted(
      document,
      loader: loader,
      receivesClicks: receivesClicks,
      reportsKey: reportsKey,
      editsText: editsText,
      canvasCommands: canvasCommands,
      analyze: analyze
    )
  }

  // MARK: - The crop panel

  @Test func `Crop mode shows the crop panel and hides the filter strip and the histogram, which come back as they were`() async throws {
    let requests = PhotoEditorWindowTests.AnalysisRequests()
    let mounted = try await Self.mountLoaded(analyze: { request in
      await requests.record(request)
      return nil
    })
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil && mounted.showsAdjustments && requests.features.isEmpty == false },
      "The editor did not open with its strip, its adjustments and its histogram"
    )
    try await mounted.settleInspector()

    try await mounted.enterCrop()
    try await mounted.wait(
      until: { mounted.filterStrip == nil },
      "The filter strip still shows in crop mode"
    )
    // The histogram is drawn by SwiftUI; it shows exactly while the canvas
    // area asks for analyses, which crop mode stops.
    #expect(mounted.model.showsHistogram == false)
    #expect(mounted.model.analysisTask == nil)
    // The canvas edits the crop: VoiceOver reads the crop's size and angle in
    // place of the zoom.
    try await mounted.wait(
      until: { (canvas.accessibilityValue() as? String)?.contains("×") == true },
      "The canvas does not edit the crop"
    )
    #expect(mounted.canvas === canvas)

    // A change of the window's document is not analysed in crop mode.
    let analysed = requests.features.count
    mounted.host.document.feature.effects.exposure = ExposureFeature(ev: 0.5)
    try await mounted.settle()
    #expect(requests.features.count == analysed)

    mounted.model.leaveCrop()
    try await mounted.wait(
      until: { mounted.filterStrip != nil && mounted.showsAdjustments && mounted.straightenSlider == nil },
      "The strip and the adjustments did not come back"
    )
    try await mounted.wait(
      until: { requests.features.last == mounted.host.document.feature },
      "The histogram did not analyse the photo again"
    )
    #expect(mounted.model.showsHistogram)
    #expect(mounted.host.writes == 0)
  }

  /// SwiftUI draws the panel's menu and buttons itself; the orientation's
  /// segmented control and the Straighten slider are AppKit controls, which
  /// the test drives. The model's tests cover the menu's choices and the
  /// buttons' actions.
  @Test func `The crop panel's orientation and Straighten drive the canvas's crop inputs`() async throws {
    let recorder = Recorder()
    let mounted = try await Self.mountLoaded(canvasCommands: recorder.canvasCommands)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.enterCrop()
    try await mounted.settleInspector()

    let orientation = try #require(mounted.inspectorViews(NSSegmentedControl.self).first, "The crop panel shows no orientation")
    #expect(orientation.segmentCount == 2)
    #expect(orientation.isEnabled == false, "Freeform has no orientation.")

    // A ratio enables the orientation, which shows the crop's: landscape.
    mounted.model.selectAspectRatio(.ratio(.sixteenByNine))
    try await mounted.wait(
      until: { orientation.isEnabled && orientation.selectedSegment == 0 },
      "The orientation does not follow the ratio"
    )
    #expect(mounted.model.lockedAspectRatio == AspectRatio(width: 16, height: 9))

    // The portrait segment turns the lock.
    orientation.selectedSegment = 1
    orientation.sendAction(orientation.action, to: orientation.target)
    try await mounted.wait(
      until: { mounted.model.lockedAspectRatio == AspectRatio(width: 9, height: 16) },
      "The portrait segment did not turn the lock"
    )

    // A key step of Straighten shows its angle without recording; its
    // key-up ends the operation.
    let straighten = try #require(mounted.straightenSlider)
    straighten.step(by: 1, modifiers: [])
    #expect(mounted.model.crop.straightenAngle == .degrees(1))
    #expect(mounted.model.crop.isStraightening)
    straighten.keyUp(with: try mounted.keyUp())
    #expect(mounted.model.crop.isStraightening == false)
    #expect(mounted.model.crop.straightenAngle == .degrees(1))

    // Square has no orientation.
    mounted.model.selectAspectRatio(.square)
    try await mounted.wait(
      until: { orientation.isEnabled == false },
      "Square did not disable the orientation"
    )
    #expect(recorder.commands.isEmpty)
    #expect(mounted.host.writes == 0, "The canvas writes the crop.")
  }

  @Test func `Return and Escape leave crop mode, and outside it the window leaves them alone`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    #expect(try mounted.pressKeyEquivalent("\r", keyCode: 36) == false)
    #expect(try mounted.pressKeyEquivalent("\u{1b}", keyCode: 53) == false)

    try await mounted.enterCrop()
    #expect(try mounted.pressKeyEquivalent("\r", keyCode: 36))
    #expect(mounted.model.isCropping == false)
    #expect(mounted.model.selectedTool == .adjust)
    try await mounted.waitForAdjustments()

    try await mounted.enterCrop()
    #expect(try mounted.pressKeyEquivalent("\u{1b}", keyCode: 53))
    #expect(mounted.model.isCropping == false)
    try await mounted.waitForAdjustments()
    #expect(try mounted.pressKeyEquivalent("\r", keyCode: 36) == false)
    #expect(try mounted.pressKeyEquivalent("\u{1b}", keyCode: 53) == false)

    // Outside crop mode Escape is the gray point's.
    mounted.model.beginGrayPointSampling()
    try await mounted.settle()
    #expect(try mounted.pressKeyEquivalent("\u{1b}", keyCode: 53))
    #expect(mounted.model.grayPointSampling == .off)
    #expect(mounted.model.isCropping == false)
    #expect(mounted.host.writes == 0)
  }

  // MARK: - What crop mode turns off

  @Test func `In crop mode Show Original is off: its menu item, and a held M`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    let hold = try #require(mounted.holdKeyMonitor)
    try await mounted.wait(
      until: { mounted.editor?.canShowOriginal == true && hold.isEnabled },
      "Show Original is not on before crop mode"
    )

    try await mounted.enterCrop()
    try await mounted.wait(
      until: { mounted.editor?.canShowOriginal == false && hold.isEnabled == false },
      "Show Original is not off in crop mode"
    )

    mounted.model.leaveCrop()
    try await mounted.wait(
      until: { mounted.editor?.canShowOriginal == true && hold.isEnabled },
      "Show Original did not come back"
    )
  }

  @Test func `In crop mode the zoom controls are off: the toolbar's buttons, the window's zoom keys and the menu bar's items`() async throws {
    let recorder = Recorder()
    let mounted = try await Self.mountLoaded(canvasCommands: recorder.canvasCommands)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.zoomButtons != nil && mounted.model.zoom != nil },
      "The toolbar does not show the zoom buttons"
    )
    try await mounted.settleInspector()
    let (zoomOut, zoomIn) = try #require(mounted.zoomButtons)
    try await mounted.wait(
      until: { zoomIn.isEnabled && mounted.editor?.canZoomIn == true },
      "Zoom In is not on at the fit"
    )

    try await mounted.enterCrop()
    try await mounted.wait(
      until: {
        zoomIn.isEnabled == false && zoomOut.isEnabled == false
          && mounted.editor?.canZoomIn == false && mounted.editor?.canZoomOut == false
      },
      "The zoom controls are not off in crop mode"
    )
    // The window leaves the keys to the menu bar, whose items are off.
    #expect(try mounted.pressKeyEquivalent("=", modifiers: .command, keyCode: 24) == false)
    #expect(try mounted.pressKeyEquivalent("+", modifiers: [.command, .shift], keyCode: 24) == false)
    #expect(try mounted.pressKeyEquivalent("-", modifiers: .command, keyCode: 27) == false)
    #expect(try mounted.pressKeyEquivalent("0", modifiers: .command, keyCode: 29) == false)
    #expect(recorder.commands.isEmpty)

    mounted.model.leaveCrop()
    try await mounted.wait(
      until: { zoomIn.isEnabled && mounted.editor?.canZoomIn == true },
      "Zoom In did not come back"
    )
    #expect(try mounted.pressKeyEquivalent("=", modifiers: .command, keyCode: 24))
    #expect(recorder.commands == [.zoomIn])
  }

  @Test func `The scene's editor follows crop mode: Crop's checkmark, and the items crop mode turns off come back`() async throws {
    let document = try Self.document()
    let loader = PreviewSourceLoader(source: document.source)
    let mounted = Mounted(document, loader: loader)
    defer { mounted.close() }

    // Until the image loads, Crop and the rotations are off, and the window
    // leaves the rotation keys to the menu bar.
    mounted.hostingView.layoutSubtreeIfNeeded()
    try #require(loader.previewSource == nil, "The image loaded before the editor first laid out")
    let loading = try #require(mounted.editor, "The reader did not find the loading editor")
    #expect(loading.canCrop == false)
    #expect(loading.canRotate == false)
    #expect(try mounted.pressKeyEquivalent("r", modifiers: .command, keyCode: 15) == false)

    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.editor?.canCrop == true && mounted.editor?.canRotate == true },
      "Crop and the rotations did not follow the load"
    )
    try await mounted.settleInspector()

    try #require(mounted.editor).actions.setCropping(true)
    try await mounted.wait(
      until: {
        guard let editor = mounted.editor else {
          return false
        }
        return editor.isCropping && editor.canRotate
          && editor.canToggleHistogram == false && editor.canToggleFilterStrip == false
          && editor.canSampleGrayPoint == false && editor.canShowOriginal == false
          && editor.isHistogramVisible == false && editor.isFilterStripVisible == false
      },
      "The scene's editor does not show crop mode"
    )
    #expect(mounted.straightenSlider != nil)

    try #require(mounted.editor).actions.setCropping(false)
    try await mounted.wait(
      until: {
        guard let editor = mounted.editor else {
          return false
        }
        return editor.isCropping == false && editor.canToggleHistogram && editor.canToggleFilterStrip
          && editor.canSampleGrayPoint && editor.isHistogramVisible && editor.isFilterStripVisible
      },
      "The scene's editor did not leave crop mode"
    )
    #expect(mounted.host.writes == 0)
  }

  // MARK: - Keys

  @Test func `Hiding the inspector leaves crop mode, also by Control-Command-I, as the menu item that shows the key does`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.enterCrop()
    try await mounted.settleInspector()
    let straighten = try #require(mounted.straightenSlider)
    let toggleInspector = #selector(NSSplitViewController.toggleInspector(_:))
    let splitViewController = try #require(
      sequence(first: straighten as NSResponder, next: \.nextResponder)
        .first { $0.responds(to: toggleInspector) } as? NSSplitViewController,
      "No split view controller above the inspector takes the toggle"
    )

    // AppKit's inspector toggle, as Hide Inspector in the menu bar.
    splitViewController.toggleInspector(nil)
    try await mounted.wait(
      until: { mounted.model.selectedTool == nil },
      "Hiding the inspector did not leave crop mode"
    )
    #expect(mounted.model.isCropping == false)
    try await mounted.settleInspector()

    // From the hidden inspector, crop mode shows it with the crop panel.
    // Control-Command-I, View > Hide Inspector's key, hides it again.
    try await mounted.enterCrop()
    try await mounted.settleInspector()
    #expect(try mounted.pressKeyEquivalent("i", modifiers: [.control, .command], keyCode: 34))
    #expect(mounted.model.selectedTool == nil)
    #expect(mounted.model.isCropping == false)
    try await mounted.settleInspector()

    // Pressed again, it shows the inspector with the adjustments.
    #expect(try mounted.pressKeyEquivalent("i", modifiers: [.control, .command], keyCode: 34))
    #expect(mounted.model.selectedTool == .adjust)
    try await mounted.wait(
      until: { mounted.showsAdjustments },
      "Control-Command-I did not show the adjustments"
    )
    #expect(mounted.host.writes == 0)
  }

  @Test func `C enters and leaves crop mode, and goes to text being edited instead`() async throws {
    let mounted = try await Self.mountLoaded(reportsKey: true, editsText: true)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    let monitor = try #require(mounted.cropKeyMonitor)
    func c(_ type: NSEvent.EventType, isRepeat: Bool = false) throws -> NSEvent {
      try #require(
        NSEvent.keyEvent(
          with: type,
          location: .zero,
          modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: mounted.window.windowNumber,
          context: nil,
          characters: "c",
          charactersIgnoringModifiers: "c",
          isARepeat: isRepeat,
          // kVK_ANSI_C
          keyCode: 8
        )
      )
    }

    // Through the application's dispatch, where the monitor watches.
    NSApplication.shared.sendEvent(try c(.keyDown))
    #expect(mounted.model.isCropping)
    #expect(monitor.consumes(try c(.keyDown, isRepeat: true)))
    #expect(mounted.model.isCropping, "A held key's repeats do nothing.")
    try await mounted.wait(
      until: { mounted.straightenSlider != nil },
      "C did not show the crop panel"
    )
    #expect(monitor.consumes(try c(.keyDown)))
    #expect(mounted.model.isCropping == false)

    // Text being edited takes the key.
    let textView = try #require(mounted.textView)
    try #require(mounted.window.makeFirstResponder(textView))
    #expect(monitor.consumes(try c(.keyDown)))
    #expect(textView.string == "c")
    #expect(mounted.model.isCropping == false)
    #expect(mounted.host.writes == 0)
  }

  @Test func `Command-R and Option-Command-R rotate: as one write outside crop mode, through the canvas in it`() async throws {
    let recorder = Recorder()
    let mounted = try await Self.mountLoaded(canvasCommands: recorder.canvasCommands)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()

    #expect(try mounted.pressKeyEquivalent("r", modifiers: .command, keyCode: 15))
    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.feature.crop.quarterTurn == .counterclockwise90)
    // Option-R types "®"; the shortcut is the key's.
    #expect(try mounted.pressKeyEquivalent("®", modifiers: [.option, .command], keyCode: 15, charactersIgnoringModifiers: "r"))
    #expect(mounted.host.writes == 2)
    #expect(mounted.host.document.feature.crop.quarterTurn == .zero)
    #expect(recorder.commands.isEmpty)

    try await mounted.enterCrop()
    #expect(try mounted.pressKeyEquivalent("r", modifiers: .command, keyCode: 15))
    #expect(try mounted.pressKeyEquivalent("®", modifiers: [.option, .command], keyCode: 15, charactersIgnoringModifiers: "r"))
    #expect(recorder.commands == [.rotateCounterclockwise, .rotateClockwise])
    #expect(mounted.host.writes == 2, "The canvas writes the turned crop.")
  }

  // MARK: - The real canvas

  /// The crop panel against `ImageEditorCanvas` itself: the lock reaches
  /// the canvas, the commands reach it through the reader's proxy, and the
  /// guide it reports reaches the panel. What the canvas writes for each
  /// operation is Brightroom's to test.
  @Test func `With the real canvas, the panel follows a turn of the locked ratio and Reset Crop`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    try await mounted.enterCrop()
    try await mounted.wait(
      until: { (canvas.accessibilityValue() as? String)?.contains("×") == true && mounted.model.crop.straightenAngle != nil },
      "The canvas did not report its crop guide"
    )
    #expect(mounted.model.crop.aspectRatio.orientation == .landscape, "The photo is landscape.")

    mounted.model.selectAspectRatio(.ratio(.sixteenByNine))
    try await mounted.settle()
    mounted.model.rotate(.counterclockwise, in: mounted.host.binding)
    try await mounted.wait(
      until: { mounted.model.crop.aspectRatio == .init(choice: .ratio(.sixteenByNine), orientation: .portrait) },
      "The panel did not follow the canvas's turn of the lock"
    )
    try await mounted.wait(
      until: { mounted.host.document.feature.crop.quarterTurn == .counterclockwise90 },
      "The turned crop did not reach the window's document"
    )

    mounted.model.resetCrop()
    try await mounted.wait(
      until: { mounted.model.crop.aspectRatio.choice == .freeform },
      "The panel did not follow the reset"
    )
    try await mounted.wait(
      until: { mounted.host.document.feature.crop.quarterTurn == .zero },
      "The reset crop did not reach the window's document"
    )
    #expect(mounted.model.crop.aspectRatio.orientation == .landscape)
  }

  /// The window's undo is an outside change to the canvas: one that keeps
  /// the crop would leave an image move still settling to write afterwards,
  /// clearing Redo, and one that moves the crop would drop it. Command-Z has
  /// the move written first, so Undo takes back the move.
  @Test func `With the real canvas, Command-Z writes an image move still settling, so the window's undo takes back the move and not the step under it`() async throws {
    let mounted = try await Self.mountLoaded(reportsKey: true, editing: { $0.crop = Self.middleCrop })
    defer { mounted.close() }
    let undoManager = UndoManager()
    mounted.host.undoManager = undoManager
    let canvas = try await mounted.drawnCanvas()
    let monitor = try #require(mounted.undoKeyMonitor)

    // A step before crop mode, in an event of its own.
    mounted.model.commit(.slider(.exposure, 40), to: mounted.host.binding)
    let exposed = mounted.host.document.feature
    try await mounted.settle()
    try #require(undoManager.groupingLevel == 0, "The exposure's undo group is still open")

    try await mounted.enterCrop()
    try await mounted.wait(
      until: { (canvas.accessibilityValue() as? String)?.contains("×") == true },
      "The canvas does not edit the crop"
    )

    // The canvas writes the move 0.2 seconds after its last input; Command-Z
    // goes down before then, and the menu bar's Undo runs after it.
    try Self.scrollGesture(on: canvas)
    #expect(mounted.host.document.feature == exposed, "The move has not been written yet.")
    #expect(monitor.handle(try Self.undoKey(in: mounted.window)))
    undoManager.undo()
    #expect(mounted.host.document.feature == exposed, "Undo takes back the move, and the exposure stays.")
    #expect(undoManager.canRedo)

    try await mounted.settle()
    #expect(mounted.host.document.feature == exposed, "Nothing is written once the image would have rested.")
    #expect(undoManager.canRedo, "The move can be redone.")

    // Redo brings the move back; Undo during a second move takes back only
    // the second.
    undoManager.redo()
    let moved = mounted.host.document.feature
    #expect(moved.crop != Self.middleCrop)
    try await mounted.settle()
    try Self.scrollGesture(on: canvas)
    #expect(monitor.handle(try Self.undoKey(in: mounted.window)))
    undoManager.undo()
    #expect(mounted.host.document.feature == moved, "Undo takes back the second move, and the first stays.")
    try await mounted.settle()
    #expect(mounted.host.document.feature == moved)
  }

  // MARK: - The adjustments around crop mode

  /// Crop mode replaces the adjustments with the crop panel; the
  /// adjustments built when it ends start where the ones before it were.
  @Test func `Leaving crop mode brings the adjustments back as they were: scrolled, and in their Color Grading layout`() async throws {
    // Only the global correction is set, so the Color Grading group opens,
    // in Global.
    let mounted = try await Self.mountLoaded(editing: {
      $0.effects.colorGrading = ColorGradingFeature(global: .init(hue: 30, saturation: 40))
    })
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    for section in AdjustmentSection.allCases where mounted.model.expandedSections.contains(section) == false {
      mounted.model.toggleExpansion(of: section)
    }
    _ = try await mounted.slider("image-editor.grading.global.luminance")

    // Reset in Global, as the group's reset button does, the controls stay in
    // Global, which new controls would not open in for a grading without
    // values.
    mounted.model.commit(.colorGrading(ColorGradingFeature()), to: mounted.host.binding)
    try await mounted.settle()
    try #require(mounted.sliders["image-editor.grading.global.luminance"] != nil)
    try #require(mounted.sliders["image-editor.grading.shadows.luminance"] == nil)

    // Scrolled down the column, which the open cards make taller than it.
    let scrollView = try #require(mounted.adjustmentsScrollView)
    let clip = scrollView.contentView
    let contentHeight = try #require(scrollView.documentView).frame.height
    let target = min(400, contentHeight - clip.bounds.height - 1)
    try #require(target > 100, "The column is too short to scroll: \(contentHeight) in \(clip.bounds.height)")
    clip.scroll(to: CGPoint(x: clip.bounds.minX, y: target))
    scrollView.reflectScrolledClipView(clip)
    try await mounted.settle()
    let offset = clip.bounds.minY
    try #require(abs(offset - target) < 1, "The column did not scroll: \(offset)")

    try await mounted.enterCrop()
    mounted.model.leaveCrop()
    try await mounted.waitForAdjustments()
    try await mounted.settle()

    let restored = try #require(mounted.adjustmentsScrollView)
    #expect(restored !== scrollView, "Crop mode built the adjustments again.")
    #expect(abs(restored.contentView.bounds.minY - offset) < 1, "The adjustments are scrolled to \(restored.contentView.bounds.minY), not \(offset).")
    #expect(mounted.sliders["image-editor.grading.global.luminance"] != nil, "The group came back open, in Global.")
    #expect(mounted.sliders["image-editor.grading.shadows.luminance"] == nil)

    // Collapsing the group and expanding it builds the controls again too.
    mounted.model.toggleColorGradingExpansion()
    try await mounted.wait(
      until: { mounted.sliders["image-editor.grading.global.luminance"] == nil },
      "Color Grading did not collapse"
    )
    mounted.model.toggleColorGradingExpansion()
    _ = try await mounted.slider("image-editor.grading.global.luminance")
    #expect(mounted.sliders["image-editor.grading.shadows.luminance"] == nil, "The group expanded in Global.")

    // So does collapsing the Color card and expanding it.
    mounted.model.toggleExpansion(of: .color)
    try await mounted.wait(
      until: { mounted.sliders["image-editor.grading.global.luminance"] == nil },
      "The Color card did not collapse"
    )
    mounted.model.toggleExpansion(of: .color)
    _ = try await mounted.slider("image-editor.grading.global.luminance")
    #expect(mounted.sliders["image-editor.grading.shadows.luminance"] == nil, "The card expanded with the group in Global.")
    #expect(mounted.host.writes == 1)
  }

  // MARK: - Events

  /// A crop of the middle of the documents' image, which leaves the image
  /// room to move under the guide.
  private static let middleCrop = CropFeature(
    topLeftRect: CGRect(x: 100, y: 50, width: 200, height: 100),
    imageSize: imageSize
  )

  /// Passes `canvas` a trackpad scroll gesture over its middle, as the
  /// trackpad sends one: a begin and a change of 20 points each, then an
  /// end, without momentum. In crop editing it moves the image under the
  /// guide, which the canvas writes 0.2 seconds after this last input.
  private static func scrollGesture(on canvas: NSView) throws {
    let window = try #require(canvas.window)
    // CGEvent scroll phases: began, changed, ended.
    for (phase, delta) in [(Int64(1), Int32(20)), (2, 20), (4, 0)] {
      let cgEvent = try #require(
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: delta, wheel2: 0, wheel3: 0)
      )
      cgEvent.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
      // The event has no window, so its location in window is its location
      // on the screen, where this window's content starts at the origin.
      let middle = CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)
      let screenPoint = window.convertPoint(toScreen: canvas.convert(middle, to: nil))
      let screenHeight = NSScreen.screens.first?.frame.height ?? 0
      cgEvent.location = CGPoint(x: screenPoint.x, y: screenHeight - screenPoint.y)
      canvas.scrollWheel(with: try #require(NSEvent(cgEvent: cgEvent)))
    }
  }

  /// A key-down of Command-Z, the menu bar's Undo, in `window`.
  private static func undoKey(in window: NSWindow) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: .command,
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        characters: "z",
        charactersIgnoringModifiers: "z",
        isARepeat: false,
        // kVK_ANSI_Z
        keyCode: 6
      )
    )
  }
}
