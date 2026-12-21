import AppKit
import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import Metal
import Observation
import os
import SwiftUI
import Testing

@testable import PhotoEditor

/// The editor in a window that is never ordered on screen, hosted as the
/// window shows it: as the window's root view, whose title, subtitle and
/// toolbar the window takes on, with a model the test hands in to drive it.
/// A window that takes clicks is ordered in far off every screen. The canvas
/// does not animate, so a zoom reaches the model before its command returns.
/// Keys and clicks go to the window in-process; nothing is posted to the
/// system.
@MainActor
@Suite(
  .serialized,
  .enabled(if: MTLCreateSystemDefaultDevice() != nil),
  .enabled(if: hasActiveDisplay(), "The inspector's animation needs a display that can draw")
)
struct PhotoEditorWindowTests {

  /// A window-side document that counts writes, observed so the views
  /// hosted over it follow it.
  @MainActor
  @Observable
  final class Host {
    var document: ImageEditorDocument
    private(set) var writes = 0

    /// Takes the reverse of each write that changes the document, as the
    /// app's window registers it with its own; nil takes nothing.
    @ObservationIgnored var undoManager: UndoManager?

    init(_ document: ImageEditorDocument) {
      self.document = document
    }

    var binding: Binding<ImageEditorDocument> {
      Binding(get: { self.document }, set: { self.write($0) })
    }

    /// Writes `new` and registers its reverse right here, as the app's
    /// `EditorWindow` does, so an undo records the redo.
    private func write(_ new: ImageEditorDocument) {
      let old = document
      document = new
      writes += 1
      guard old != new else {
        return
      }
      undoManager?.registerUndo(withTarget: self) { host in
        MainActor.assumeIsolated {
          host.write(old)
        }
      }
    }
  }

  /// Canvas commands that record what the editor asks of the canvas, in
  /// place of the canvas's own: the canvas's zoom and crop are Brightroom's
  /// to test, and the editor only asks for them and shows what the canvas
  /// reports.
  @MainActor
  final class CanvasCommandRecorder {

    enum Command: Equatable {
      case zoomIn
      case zoomOut
      case zoomToFit
      case zoomToFraction(Double)
      case resetCrop
      case rotateCounterclockwise
      case rotateClockwise
      case applyPendingCrop
    }

    private(set) var commands: [Command] = []

    var canvasCommands: CanvasCommands {
      CanvasCommands(
        zoomIn: { [weak self] in self?.commands.append(.zoomIn) },
        zoomOut: { [weak self] in self?.commands.append(.zoomOut) },
        zoomToFit: { [weak self] in self?.commands.append(.zoomToFit) },
        zoomToFraction: { [weak self] in self?.commands.append(.zoomToFraction($0)) },
        resetCrop: { [weak self] in self?.commands.append(.resetCrop) },
        rotateCounterclockwise: { [weak self] in self?.commands.append(.rotateCounterclockwise) },
        rotateClockwise: { [weak self] in self?.commands.append(.rotateClockwise) },
        applyPendingCrop: { [weak self] in self?.commands.append(.applyPendingCrop) }
      )
    }
  }

  /// The editor as the window's root view, titled by its window.
  struct EditorHost: View {
    let host: Host
    let loader: PreviewSourceLoader
    let filterGroups: [FilterGroup]
    let model: PhotoEditorModel
    let canvasCommands: CanvasCommands?
    let reducesMotion: Bool

    var body: some View {
      let editor = PhotoEditorContent(
        document: host.binding,
        previewSourceLoader: loader,
        filterGroups: filterGroups,
        model: model,
        areAnimationsEnabled: false,
        canvasCommands: canvasCommands
      )
      .navigationTitle(PhotoEditorWindowTests.title)
      .navigationSubtitle(PhotoEditorWindowTests.subtitle)

      if reducesMotion {
        editor.environment(\._accessibilityReduceMotion, true)
      } else {
        editor
      }
    }
  }

  /// The editor hosted in a 1200 × 800 window.
  @MainActor
  final class Mounted: WindowFixture {

    let host: Host
    let loader: PreviewSourceLoader
    let model: PhotoEditorModel
    let window: NSWindow
    let hostingView: NSView

    /// - Parameters:
    ///   - receivesClicks: Orders the window in far off every screen, so
    ///     SwiftUI handles clicks in it.
    ///   - reducesMotion: The editor sees Reduce Motion on, so a scroll the
    ///     editor animates happens at once: an animated scroll needs a
    ///     display, which a window off every screen does not have.
    ///   - canvasCommands: The model's zoom commands; nil sends them to the
    ///     canvas.
    ///   - adjustmentRendering: The model's calculations; GradingKit's, as
    ///     the app's, by default.
    init(
      _ document: ImageEditorDocument,
      loader: PreviewSourceLoader,
      filterGroups: [FilterGroup] = PhotoEditorWindowTests.filterGroups,
      receivesClicks: Bool = false,
      reducesMotion: Bool = false,
      canvasCommands: CanvasCommands? = nil,
      adjustmentRendering: AdjustmentRendering = .gradingKit,
      analyze: @escaping @Sendable (PhotoEditorModel.AnalysisRequest) async -> PhotoEditorModel.AnalysisResult? = {
        _ in nil
      }
    ) {
      host = Host(document)
      self.loader = loader
      model = PhotoEditorModel(
        documentAtStart: document,
        adjustmentRendering: adjustmentRendering,
        analyze: analyze
      )
      let hostingView = NSHostingView(
        rootView: EditorHost(
          host: host,
          loader: loader,
          filterGroups: filterGroups,
          model: model,
          canvasCommands: canvasCommands,
          reducesMotion: reducesMotion
        )
      )
      // The window takes the editor's title, subtitle and toolbar items.
      hostingView.sceneBridgingOptions = [.title, .toolbars]
      self.hostingView = hostingView
      window = Self.makeWindow(
        showing: hostingView,
        size: CGSize(width: 1200, height: 800),
        receivesClicks: receivesClicks
      )
    }

    /// The toolbar's buttons that are `NSButton`s: SwiftUI backs a
    /// borderless toolbar button with one, and draws the others itself.
    var toolbarBorderlessButtons: [NSButton] {
      (window.toolbar?.items ?? []).compactMap(\.view).flatMap { Self.all(NSButton.self, in: $0) }
    }
  }

  /// The analysis requests an editor made, answered with no analysis.
  @MainActor
  final class AnalysisRequests {
    private(set) var requests: [PhotoEditorModel.AnalysisRequest] = []

    var features: [ImageEditorFeature] {
      requests.map(\.feature)
    }

    func record(_ request: PhotoEditorModel.AnalysisRequest) {
      requests.append(request)
    }
  }

  static let title = "gaku"
  static let subtitle = "2020-11-02 13:35 · 400 × 200"

  /// One group of one preset, so the editor shows its filter strip.
  static var filterGroups: [FilterGroup] {
    [
      FilterGroup(
        title: "C",
        name: "Color",
        color: .gray,
        filters: [FilterFeature(name: "Warm", id: "warm", effects: [AnyImageEffect(BrightnessFeature(value: 0.1))])]
      )
    ]
  }

  /// One group of more presets than the strip shows, so it scrolls and
  /// shows its scroller while scrollers are legacy.
  private static var manyFilterGroups: [FilterGroup] {
    [
      FilterGroup(
        title: "C",
        name: "Color",
        color: .gray,
        filters: (0..<30).map {
          FilterFeature(name: "Preset \($0)", id: "preset-\($0)", effects: [AnyImageEffect(BrightnessFeature(value: 0.1))])
        }
      )
    ]
  }

  /// Where preset `index` of the first group starts along the strip's
  /// scrolled content, which begins after the 12-point end padding: after
  /// the 60-point Original tile, 8 points, and the group's 32-point tile,
  /// each preset 60 points wide.
  static func presetStart(_ index: Int) -> CGFloat {
    60 + 8 + 32 + 60 * CGFloat(index)
  }

  private static func document(
    _ change: (inout ImageEditorFeature) -> Void = { _ in }
  ) throws -> ImageEditorDocument {
    var document = ImageEditorDocument(
      source: SourceImage(cgImage: try Fixtures.makeCGImage(width: 400, height: 200))
    )
    change(&document.feature)
    return document
  }

  /// A loader of `document`'s image that has already loaded it.
  private static func loadedLoader(of document: ImageEditorDocument) async throws -> PreviewSourceLoader {
    let loader = PreviewSourceLoader(source: document.source)
    await loader.load()
    try #require(loader.previewSource != nil, "The image did not load")
    return loader
  }

  /// Brightroom's standard calculations, except an exposure that leaves the
  /// image as it is and records each value it renders into `rendered`, from
  /// whichever thread renders it.
  private static func recordingExposures(into rendered: OSAllocatedUnfairLock<[Double]>) -> AdjustmentRendering {
    let identity = AdjustmentRendering.Identity(
      implementation: "PhotoEditorTests.recording-exposure",
      version: "1",
      configuration: ""
    )
    var setup = AdjustmentRendering.Setup()
    setup.replace(ExposureFeature.self, with: .init(identity: identity) { feature, image, _ in
      rendered.withLock { $0.append(feature.ev) }
      return image
    })
    return setup.makeRendering()
  }

  /// The editor over a document whose image has already loaded, its feature
  /// changed by `change`.
  private static func mountLoaded(
    receivesClicks: Bool = false,
    canvasCommands: CanvasCommands? = nil,
    analyze: @escaping @Sendable (PhotoEditorModel.AnalysisRequest) async -> PhotoEditorModel.AnalysisResult? = {
      _ in nil
    },
    editing change: (inout ImageEditorFeature) -> Void = { _ in }
  ) async throws -> Mounted {
    let document = try document(change)
    return Mounted(
      document,
      loader: try await loadedLoader(of: document),
      receivesClicks: receivesClicks,
      canvasCommands: canvasCommands,
      analyze: analyze
    )
  }

  @Test func `Mounting writes nothing, the window shows its title, and the canvas shows the photo fitted`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }

    // Found by the name the editor gives the photo.
    let canvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.window.title == Self.title && mounted.window.subtitle == Self.subtitle },
      "The window does not show its title and subtitle"
    )

    // The fit a frame reported reaches the model, as late as the next turn,
    // and VoiceOver reads the same zoom.
    try await mounted.wait(
      until: {
        mounted.model.zoom != nil
          && canvas.accessibilityValue() as? String == mounted.model.zoom?.percent.formatted(.percent)
      },
      "The canvas's zoom did not reach the model"
    )
    #expect(mounted.model.zoom?.isFitted == true)
    #expect(mounted.host.writes == 0)
  }

  @Test func `The filter strip and the canvas appear once the image has loaded`() async throws {
    let document = try Self.document()
    let loader = PreviewSourceLoader(source: document.source)
    let mounted = Mounted(document, loader: loader)
    defer { mounted.close() }

    // The editor starts the loader as it first lays out. The load publishes
    // its result on the main actor, which the test holds until it waits.
    mounted.hostingView.layoutSubtreeIfNeeded()
    try #require(loader.previewSource == nil, "The image loaded before the editor first laid out")
    #expect(mounted.filterStrip == nil)
    #expect(mounted.canvas == nil)

    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear after the load"
    )
    #expect(mounted.host.writes == 0)
  }

  @Test func `The filter strip takes the arrow keys once clicked, not when the window opens`() async throws {
    let mounted = try await Self.mountLoaded(receivesClicks: true)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear"
    )
    let strip = try #require(mounted.filterStrip)

    // As the window does when it first becomes key: the first view of its
    // key view loop takes the keyboard.
    mounted.window.selectKeyView(following: mounted.hostingView)
    try await mounted.settle()
    try mounted.press(.rightArrow)
    try await mounted.settle()
    #expect(mounted.host.writes == 0, "The arrow changed the filter before the strip was clicked.")

    // A click on the preset's tile, after the end padding, Original and the
    // group's tile, selects it and gives the strip the keyboard.
    let frame = strip.convert(strip.bounds, to: nil)
    try mounted.click(at: CGPoint(x: frame.minX + 12 + Self.presetStart(0) + 30, y: frame.midY))
    try await mounted.wait(
      until: { mounted.host.writes == 1 },
      "The click did not select the preset"
    )
    #expect(mounted.host.document.feature.effects.preset?.id == "warm")

    try mounted.press(.leftArrow)
    try await mounted.wait(
      until: { mounted.host.writes == 2 },
      "The arrow did not select the tile before the preset"
    )
    #expect(mounted.host.document.feature.effects.preset == nil)
  }

  @Test func `Hiding the filter strip, the histogram and the inspector keeps the canvas and writes nothing`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear"
    )
    // The inspector animates in as the editor opens.
    try await mounted.settleInspector()
    let bounds = canvas.bounds

    // The canvas takes the strip's height.
    mounted.model.setFilterStripVisible(false)
    try await mounted.wait(
      until: { mounted.filterStrip == nil && canvas.bounds.height > bounds.height },
      "The canvas did not take the filter strip's place"
    )
    #expect(mounted.canvas === canvas)

    mounted.model.setHistogramVisible(false)
    try await mounted.settle()
    #expect(mounted.canvas === canvas)

    // Unanimated, so the inspector goes at once rather than on a later frame.
    withTransaction(\.disablesAnimations, true) {
      mounted.model.setInspectorPresented(false)
    }
    try await mounted.wait(
      until: { canvas.bounds.width > bounds.width },
      "The canvas did not take the inspector's place"
    )
    #expect(mounted.canvas === canvas)

    // The model's zoom commands still reach the same canvas.
    mounted.model.zoomIn()
    try await mounted.wait(
      until: { mounted.model.zoom?.isFitted == false },
      "The model's zoom did not reach the canvas"
    )
    #expect(mounted.canvas === canvas)
    #expect(mounted.host.writes == 0)
  }

  @Test func `The zoom buttons take 24-point squares, and every toolbar item shows in the narrowest window`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    let toolbar = try #require(mounted.window.toolbar)
    try await mounted.wait(
      until: { mounted.toolbarBorderlessButtons.count == 2 },
      "The toolbar does not show the zoom buttons"
    )

    for button in mounted.toolbarBorderlessButtons {
      #expect(button.frame.size == CGSize(width: 24, height: 24))
    }

    // The editor's minimum width beside the inspector.
    mounted.window.setContentSize(CGSize(width: 810, height: 464))
    try await mounted.settle()
    #expect(toolbar.visibleItems?.count == toolbar.items.count)
  }

  @Test func `The toolbar's zoom buttons follow the zoom the canvas reports, and ask the canvas to zoom`() async throws {
    let recorder = CanvasCommandRecorder()
    let mounted = try await Self.mountLoaded(canvasCommands: recorder.canvasCommands)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.toolbarBorderlessButtons.count == 2 && mounted.model.zoom != nil },
      "The toolbar does not show the zoom buttons"
    )
    // The canvas reports a new fit while the inspector animates in; after
    // that, only the zooms reported below change it.
    try await mounted.settleInspector()
    let fit = try #require(mounted.model.zoom)
    // Zoom Out, then Zoom In, either side of the zoom slider, which SwiftUI
    // draws itself.
    let buttons = mounted.toolbarBorderlessButtons.sorted {
      $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX
    }
    let zoomOut = buttons[0]
    let zoomIn = buttons[1]

    // At the fit, Zoom Out is disabled.
    try await mounted.wait(
      until: { zoomOut.isEnabled == false && zoomIn.isEnabled },
      "The zoom buttons do not follow the fit"
    )
    zoomIn.performClick(nil)
    #expect(recorder.commands == [.zoomIn])

    // At the largest zoom, Zoom In is.
    mounted.model.canvasDidReportZoom(
      .init(scale: fit.maximumScale, fitScale: fit.fitScale, maximumScale: fit.maximumScale, displayScale: fit.displayScale)
    )
    try await mounted.wait(
      until: { zoomOut.isEnabled && zoomIn.isEnabled == false },
      "The zoom buttons do not follow the largest zoom"
    )
    zoomOut.performClick(nil)
    #expect(recorder.commands == [.zoomIn, .zoomOut])
    #expect(mounted.host.writes == 0)
  }

  @Test func `Command-equals, Command-plus, Command-minus and Command-0 ask the canvas to zoom`() async throws {
    let recorder = CanvasCommandRecorder()
    let mounted = try await Self.mountLoaded(canvasCommands: recorder.canvasCommands)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()

    // The window takes each key, so the menu bar never runs it a second time.
    #expect(try mounted.pressKeyEquivalent("=", modifiers: .command, keyCode: 24))
    #expect(try mounted.pressKeyEquivalent("+", modifiers: [.command, .shift], keyCode: 24))
    #expect(try mounted.pressKeyEquivalent("-", modifiers: .command, keyCode: 27))
    #expect(try mounted.pressKeyEquivalent("0", modifiers: .command, keyCode: 29))
    #expect(recorder.commands == [.zoomIn, .zoomIn, .zoomOut, .zoomToFit])
    #expect(mounted.host.writes == 0)
  }

  @Test func `At the fit the photo keeps 12 points from the image column's edges and 20 from the filter strip's tiles`() async throws {
    // A portrait image, so the photo fills the canvas's height inside the
    // margin.
    let document = ImageEditorDocument(
      source: SourceImage(cgImage: try Fixtures.makeCGImage(width: 200, height: 400))
    )
    let mounted = Mounted(
      document,
      loader: try await Self.loadedLoader(of: document),
      filterGroups: Self.manyFilterGroups,
      receivesClicks: true
    )
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear"
    )
    let strip = try #require(mounted.filterStrip)

    // The photo at the fit the canvas reports: 400 output pixels tall, so it
    // fills the canvas's height but 12 points at the top and the bottom, and
    // is narrower than its width but 12 points at each side.
    try await mounted.wait(
      until: {
        guard let zoom = mounted.model.zoom else {
          return false
        }
        return abs(zoom.fitScale * 400 - (canvas.bounds.height - 24)) < 1e-6
      },
      "At the fit the photo does not keep 12 points from the canvas's top and bottom"
    )
    let zoom = try #require(mounted.model.zoom)
    #expect(zoom.isFitted)
    #expect(zoom.fitScale * 200 <= canvas.bounds.width - 24)

    // The strip starts where the canvas ends: 80 points for its row of
    // tiles, which it shows whole, and under it the room a legacy scroller
    // takes. Window coordinates run up.
    let canvasFrame = canvas.convert(canvas.bounds, to: nil)
    let stripFrame = strip.convert(strip.bounds, to: nil)
    let scroller = NSScroller.preferredScrollerStyle == .legacy
      ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
      : 0
    #expect(abs(stripFrame.maxY - canvasFrame.minY) < 1e-6)
    #expect(abs(stripFrame.height - (80 + scroller)) < 1e-6)
    #expect(abs(strip.contentView.frame.height - 80) < 1e-6)

    // Clicks just outside and just inside the tiles find them where the
    // margins put them: Original 12 points from the strip's leading edge and
    // 8 below its top, then 8 points, the group's tile, which takes no
    // clicks, and the first preset after it, at 112.
    func click(_ x: CGFloat, belowTop y: CGFloat) throws {
      try mounted.click(at: CGPoint(x: stripFrame.minX + x, y: stripFrame.maxY - y))
    }
    let firstPreset = 12 + Self.presetStart(0)
    try click(firstPreset - 1, belowTop: 40)
    try await mounted.settle()
    #expect(mounted.host.writes == 0, "A click on the group's tile selected a preset.")
    try click(firstPreset + 1, belowTop: 40)
    try await mounted.wait(
      until: { mounted.host.writes == 1 },
      "A click just inside the first preset did not select it"
    )
    try click(42, belowTop: 7)
    try await mounted.settle()
    #expect(mounted.host.writes == 1, "A click above Original selected it.")
    try click(42, belowTop: 9)
    try await mounted.wait(
      until: { mounted.host.writes == 2 },
      "A click just inside Original did not select it"
    )
  }

  @Test func `When every tile shows, the filter strip keeps no room for a scroller, and its tiles keep 8 points from its top and 12 from its bottom`() async throws {
    let mounted = try await Self.mountLoaded(receivesClicks: true)
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear"
    )
    try await mounted.settle()
    let strip = try #require(mounted.filterStrip)

    // Original, the group's tile and the one preset show whole, so a legacy
    // scroller hides, and the strip is the tiles' row alone, directly under
    // the canvas. Window coordinates run up.
    let canvasFrame = canvas.convert(canvas.bounds, to: nil)
    let stripFrame = strip.convert(strip.bounds, to: nil)
    #expect(abs(stripFrame.maxY - canvasFrame.minY) < 1e-6)
    #expect(abs(stripFrame.height - 80) < 1e-6)

    // Clicks just outside the preset's top and bottom miss it; one just
    // inside its top selects it.
    func click(belowTop y: CGFloat) throws {
      try mounted.click(at: CGPoint(x: stripFrame.minX + 12 + Self.presetStart(0) + 30, y: stripFrame.maxY - y))
    }
    try click(belowTop: 7)
    try click(belowTop: 69)
    try await mounted.settle()
    #expect(mounted.host.writes == 0, "A click outside the preset's row selected it.")
    try click(belowTop: 9)
    try await mounted.wait(
      until: { mounted.host.writes == 1 },
      "A click just inside the preset did not select it"
    )
  }

  @Test func `A click leaves the filter strip still unless its tile is cut off, and other selections centre their tile`() async throws {
    let document = try Self.document()
    let groups = Self.manyFilterGroups
    let mounted = Mounted(
      document,
      loader: try await Self.loadedLoader(of: document),
      filterGroups: groups,
      receivesClicks: true,
      reducesMotion: true
    )
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear"
    )
    let strip = try #require(mounted.filterStrip)
    let stripFrame = strip.convert(strip.bounds, to: nil)
    // The strip's scroll view runs on under the inspector, which insets its
    // content, so the tiles show across the image column: the canvas's
    // width.
    let width = canvas.bounds.width

    // The clip view's origin is the scroll offset, -12 (the end padding) at
    // the start.
    var offset: CGFloat {
      strip.contentView.bounds.minX
    }
    func centredOffset(ofPreset index: Int) -> CGFloat {
      Self.presetStart(index) + 30 - width / 2
    }
    func click(atStripX x: CGFloat) throws {
      try mounted.click(at: CGPoint(x: stripFrame.minX + x, y: stripFrame.maxY - 40))
    }
    try await mounted.wait(until: { offset == -12 }, "The strip does not start at its end padding")

    // A change from outside the strip, such as an undo, centres its preset.
    mounted.host.document.feature.effects.preset = groups[0].filters[10]
    try await mounted.wait(
      until: { abs(offset - centredOffset(ofPreset: 10)) < 0.5 },
      "The window's selection was not centred"
    )
    let centred = offset

    // A click on a preset that shows whole leaves the strip where it is.
    try click(atStripX: Self.presetStart(6) + 30 - offset)
    try await mounted.wait(until: { mounted.host.writes == 1 }, "The click did not select preset 6")
    #expect(mounted.host.document.feature.effects.preset?.id == "preset-6")
    try await mounted.settle()
    #expect(offset == centred)

    // The strip's trailing edge cuts preset 17, most of which shows: a click
    // scrolls it in until its end stands 12 points inside the edge.
    let trailingCutStart = Self.presetStart(17) - offset
    try #require(
      trailingCutStart < width - 20 && trailingCutStart + 60 > width,
      "The trailing edge does not cut preset 17 at a width of \(width)"
    )
    try click(atStripX: (trailingCutStart + width) / 2)
    try await mounted.wait(until: { mounted.host.writes == 2 }, "The click did not select preset 17")
    #expect(mounted.host.document.feature.effects.preset?.id == "preset-17")
    let trailingRevealed = Self.presetStart(17) + 60 - (width - 12)
    try await mounted.wait(
      until: { abs(offset - trailingRevealed) < 0.5 },
      "Preset 17 did not scroll just into view"
    )

    // The arrow keys centre the preset they select.
    try mounted.press(.leftArrow)
    try await mounted.wait(until: { mounted.host.writes == 3 }, "The arrow did not select preset 16")
    try await mounted.wait(
      until: { abs(offset - centredOffset(ofPreset: 16)) < 0.5 },
      "The arrow's selection was not centred"
    )

    // The leading edge now cuts preset 9, most of which shows: a click
    // scrolls it in until it starts 12 points inside the edge.
    let leadingCutStart = Self.presetStart(9) - offset
    try #require(
      leadingCutStart < 0 && leadingCutStart + 60 > 20,
      "The leading edge does not cut preset 9 at a width of \(width)"
    )
    try click(atStripX: (leadingCutStart + 60) / 2)
    try await mounted.wait(until: { mounted.host.writes == 4 }, "The click did not select preset 9")
    let leadingRevealed = Self.presetStart(9) - 12
    try await mounted.wait(
      until: { abs(offset - leadingRevealed) < 0.5 },
      "Preset 9 did not scroll just into view"
    )
    try await mounted.settle()
    #expect(abs(offset - leadingRevealed) < 0.5)
  }

  @Test func `Zoomed in, a click gives the photo the keyboard, and VoiceOver reads its name and zoom`() async throws {
    let mounted = try await Self.mountLoaded(receivesClicks: true)
    defer { mounted.close() }
    // Found by the name the editor gives the photo.
    let canvas = try await mounted.drawnCanvas()

    // Unanimated, the zoom reaches the model before the command returns.
    mounted.model.zoomIn()
    let zoom = try #require(mounted.model.zoom)
    #expect(zoom.isFitted == false)
    #expect(canvas.accessibilityValue() as? String == zoom.percent.formatted(.percent))

    try mounted.click(at: canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil))
    try await mounted.wait(
      until: { mounted.window.firstResponder === canvas },
      "A click on the zoomed photo did not give it the keyboard"
    )
    #expect(mounted.model.zoom == zoom)
    #expect(mounted.host.writes == 0)
  }

  @Test func `The image column, which the photo's focus ring stays inside, lies in the window's content, beside the inspector and above the filter strip`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    let canvas = try await mounted.drawnCanvas()
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The filter strip did not appear"
    )
    try await mounted.settleInspector()
    let strip = try #require(mounted.filterStrip)
    let inspector = try #require(exposure.enclosingScrollView, "The inspector's slider is not in a scroll view")

    // Zoomed in, the photo takes the keyboard, and with Full Keyboard Access
    // the canvas draws the system focus ring inside its own edges. Its edges
    // are the image column's, which end at the toolbar, the window's leading
    // edge, the inspector and the filter strip. Window coordinates run up.
    mounted.model.zoomIn()
    #expect(mounted.model.zoom?.isFitted == false)
    let column = canvas.convert(canvas.bounds, to: nil)
    #expect(mounted.window.contentLayoutRect.contains(column))
    #expect(column.minX == 0)
    #expect(column.maxX <= inspector.convert(inspector.bounds, to: nil).minX)
    #expect(column.minY >= strip.convert(strip.bounds, to: nil).maxY - 1e-6)
    #expect(mounted.host.writes == 0)
  }

  @Test func `Control-Command-I hides and shows the adjustments, also after the inspector was collapsed`() async throws {
    let mounted = try await Self.mountLoaded()
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    #expect(mounted.model.selectedTool == .adjust)

    // The inspector reports its presentation while it animates, so each
    // press waits that out.
    #expect(try mounted.pressKeyEquivalent("i", modifiers: [.control, .command], keyCode: 34))
    #expect(mounted.model.selectedTool == nil)
    try await mounted.settleInspector()
    #expect(mounted.model.selectedTool == nil)

    #expect(try mounted.pressKeyEquivalent("i", modifiers: [.control, .command], keyCode: 34))
    #expect(mounted.model.selectedTool == .adjust)
    try await mounted.settleInspector()
    #expect(mounted.model.selectedTool == .adjust)

    // As dragging the inspector closed reports it.
    mounted.model.setInspectorPresented(false)
    try await mounted.settleInspector()
    #expect(try mounted.pressKeyEquivalent("i", modifiers: [.control, .command], keyCode: 34))
    #expect(mounted.model.selectedTool == .adjust)
    try await mounted.settleInspector()
    #expect(mounted.model.selectedTool == .adjust)
    #expect(mounted.host.writes == 0)
  }

  @Test func `Control-Command-I during a grading wheel's drag writes what the drag shows once, and the next grading change writes`() async throws {
    let tint = ColorGradingFeature.Correction(hue: 30, saturation: 40)
    let mounted = try await Self.mountLoaded(receivesClicks: true, editing: {
      $0.effects.colorGrading = ColorGradingFeature(shadows: tint)
    })
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()

    // The Light card closes, so the Color card's grading wheels show in the
    // window.
    mounted.model.toggleExpansion(of: .light)
    let frame = try await mounted.wheelFrame(aboveLuminanceSlider: "image-editor.grading.shadows.luminance")
    try await mounted.settle()
    try #require(mounted.window.contentLayoutRect.contains(frame), "The shadows wheel is out of the window")

    // The press grabs the shadows puck, and the drag moves it 10 points.
    let puck = Mounted.puck(of: tint, inWheelAt: frame)
    let dragged = CGPoint(x: puck.x + 10, y: puck.y)
    try mounted.mouse(.leftMouseDown, at: puck)
    try mounted.mouse(.leftMouseDragged, at: dragged)
    try await mounted.wait(
      until: { mounted.model.displayedFeature(of: mounted.host.document).effects.colorGrading?.shadows != tint },
      "The drag shows nothing"
    )
    let shown = mounted.model.displayedFeature(of: mounted.host.document).effects.colorGrading
    #expect(mounted.host.writes == 0)

    // The inspector hides before the mouse-up, which then ends nothing.
    #expect(try mounted.pressKeyEquivalent("i", modifiers: [.control, .command], keyCode: 34))
    try await mounted.wait(
      until: { mounted.host.writes == 1 },
      "The drag the inspector cut short was not written"
    )
    try await mounted.settleInspector()
    try mounted.mouse(.leftMouseUp, at: dragged)
    try await mounted.settle()
    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.feature.effects.colorGrading == shown)

    let next = ColorGradingFeature(shadows: .init(hue: 30, saturation: 40, luminance: 1))
    mounted.model.commit(.colorGrading(next), to: mounted.host.binding)
    #expect(mounted.host.writes == 2)
    #expect(mounted.host.document.feature.effects.colorGrading == next)
  }

  /// The canvas area hands the canvas and the histogram one feature, the
  /// model's `canvasFeature(of:previewSource:)`; the test checks the histogram's request
  /// and that feature. That the canvas draws the feature it is given is
  /// Brightroom's to test: no public API reads what the canvas draws.
  @Test func `A write by the window reaches the histogram's request and the canvas's feature, and nothing is written back`() async throws {
    let requests = AnalysisRequests()
    let mounted = try await Self.mountLoaded(analyze: { request in
      await requests.record(request)
      return nil
    })
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()

    // The window's own change, as an undo would make it.
    mounted.host.document.feature.effects.exposure = ExposureFeature(ev: 0.5)
    let written = mounted.host.document.feature
    try await mounted.wait(
      until: { requests.features.last == written },
      "The histogram did not analyse the window's write"
    )
    #expect(mounted.model.canvasFeature(of: mounted.host.document, previewSource: mounted.loader.previewSource) == written)
    #expect(mounted.model.displayedFeature(of: mounted.host.document) == written)
    #expect(mounted.host.writes == 0)
  }

  /// No public API reads what the canvas draws, so the model's calculations
  /// record the exposure they render. The analysis gives nothing and the
  /// strip's preset has no exposure, so only the canvas renders this one.
  @Test func `The canvas renders the photo with the model's calculations`() async throws {
    let rendered = OSAllocatedUnfairLock<[Double]>(initialState: [])
    let document = try Self.document { $0.effects.exposure = ExposureFeature(ev: 0.5) }
    let mounted = Mounted(
      document,
      loader: try await Self.loadedLoader(of: document),
      adjustmentRendering: Self.recordingExposures(into: rendered)
    )
    defer { mounted.close() }

    try await mounted.wait(
      until: { rendered.withLock { $0.contains(0.5) } },
      "The canvas did not render the exposure with the model's calculations"
    )
  }

  /// The document has no preset, so only the preset's swatch renders its
  /// exposure.
  @Test func `The filter swatches render their presets with the model's calculations`() async throws {
    let rendered = OSAllocatedUnfairLock<[Double]>(initialState: [])
    let document = try Self.document()
    let brighter = FilterFeature(name: "Brighter", id: "brighter", effects: [AnyImageEffect(ExposureFeature(ev: 0.25))])
    let mounted = Mounted(
      document,
      loader: try await Self.loadedLoader(of: document),
      filterGroups: [FilterGroup(title: "C", name: "Color", color: .gray, filters: [brighter])],
      adjustmentRendering: Self.recordingExposures(into: rendered)
    )
    defer { mounted.close() }

    try await mounted.wait(
      until: { rendered.withLock { $0.contains(0.25) } },
      "The swatch did not render its preset with the model's calculations"
    )
  }

  // MARK: - Another image

  /// The editor as the window shows it, `PhotoEditorView`, with a reader of
  /// the scene's focused editor beside it.
  struct ViewHost: View {
    let host: Host
    let reader: PhotoEditorCommandsTests.FocusedEditorReader.Box

    var body: some View {
      PhotoEditorView(document: host.binding, filterGroups: PhotoEditorWindowTests.filterGroups)
        .background {
          PhotoEditorCommandsTests.FocusedEditorReader(box: reader)
        }
    }
  }

  /// `PhotoEditorView` hosted in a 1200 × 800 window, with the model of the
  /// editor it shows read from the scene's focused editor.
  @MainActor
  final class ViewMounted: WindowFixture {

    let host: Host
    let reader = PhotoEditorCommandsTests.FocusedEditorReader.Box()
    let window: NSWindow
    let hostingView: NSView

    init(_ document: ImageEditorDocument) {
      host = Host(document)
      let hostingView = NSHostingView(rootView: ViewHost(host: host, reader: reader))
      hostingView.sceneBridgingOptions = [.title, .toolbars]
      self.hostingView = hostingView
      window = Self.makeWindow(showing: hostingView, size: CGSize(width: 1200, height: 800), receivesClicks: false)
    }

    /// The model of the editor the scene publishes.
    var model: PhotoEditorModel? {
      reader.editor?.actions.model
    }
  }

  @Test func `Opening another image never shows the first image's pixels or state`() async throws {
    // A red landscape image, then a blue portrait one: their fits differ, and
    // so do their pixels.
    let first = ImageEditorDocument(
      source: SourceImage(cgImage: try Fixtures.makeCGImage(width: 400, height: 200))
    )
    let blue = CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)
    let second = ImageEditorDocument(
      source: SourceImage(cgImage: try Fixtures.makeCGImage(width: 100, height: 400, color: blue))
    )
    let mounted = ViewMounted(first)
    defer { mounted.close() }
    let firstCanvas = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.model?.zoom != nil && mounted.filterStrip != nil },
      "The first image's editor did not show"
    )
    let firstModel = try #require(mounted.model)

    // The first image's editor zoomed in, with its strip and histogram
    // hidden, Light collapsed and an edit written.
    firstModel.setZoomFraction(0.5)
    #expect(firstModel.zoom?.isFitted == false)
    firstModel.setFilterStripVisible(false)
    firstModel.setHistogramVisible(false)
    firstModel.toggleExpansion(of: .light)
    firstModel.commit(.slider(.exposure, 40), to: mounted.host.binding)
    #expect(mounted.host.writes == 1)
    try await mounted.settle()

    // The window opens the second image. At every layout until the second
    // image's canvas has drawn, the window shows neither the first image's
    // canvas nor its editor.
    mounted.host.document = second
    var showedFirstCanvas = false
    var showedFirstEditor = false
    try await mounted.wait(
      until: {
        if mounted.canvas === firstCanvas {
          showedFirstCanvas = true
        }
        if let model = mounted.model, model.source != mounted.host.document.source {
          showedFirstEditor = true
        }
        guard let canvas = mounted.canvas, canvas !== firstCanvas else {
          return false
        }
        return canvas.accessibilityValue() != nil && mounted.model?.zoom != nil
      },
      "The second image's canvas did not draw"
    )
    #expect(showedFirstCanvas == false, "The first image's canvas showed over the second image.")
    #expect(showedFirstEditor == false, "The scene published the first image's editor over the second image.")
    let secondCanvas = try #require(mounted.canvas)
    let secondModel = try #require(mounted.model)
    #expect(secondModel !== firstModel)
    #expect(secondModel.source == second.source)

    // The canvas shows the second image at its fit: 400 output pixels tall
    // and narrow, it fills the canvas's height but 12 points at the top and
    // the bottom, where the wide first image filled its width.
    try await mounted.wait(
      until: {
        guard let zoom = secondModel.zoom else {
          return false
        }
        return zoom.isFitted && abs(zoom.fitScale * 400 - (secondCanvas.bounds.height - 24)) < 1e-6
      },
      "The canvas does not show the second image at its fit"
    )

    // The second image's editor starts afresh: its strip and histogram
    // shown, Light open, and nothing written.
    #expect(secondModel.isFilterStripVisible)
    #expect(secondModel.isHistogramVisible)
    #expect(secondModel.expandedSections.contains(.light))
    #expect(secondModel.displayedFeature(of: mounted.host.document) == second.feature)
    try await mounted.wait(
      until: { mounted.filterStrip != nil },
      "The second image's filter strip did not appear"
    )

    // Its histogram measures the blue image: the blue channel's pixels sit
    // high, the red channel's low.
    try await mounted.wait(
      until: { secondModel.analysis != nil },
      "The second image was not analysed"
    )
    let histogram = try #require(secondModel.analysis?.histogram)
    func peak(_ bins: [UInt32]) -> Int {
      bins.indices.max { bins[$0] < bins[$1] } ?? 0
    }
    #expect(peak(histogram.blue) > peak(histogram.red), "The histogram does not measure the blue image.")
    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.source == second.source)
  }

  // MARK: - RAW

  /// The editor asks the shared loader for the document's RAW development,
  /// so the first pixels are developed as the document says, and an Exposure
  /// write develops the RAW once more: the canvas keeps its view and zoom,
  /// the model learns which development the pixels have, and the histogram
  /// measures them without an approximation.
  @Test func `A RAW photo shows its development, and an Exposure write develops it again under the same canvas`() async throws {
    let requests = AnalysisRequests()
    let document = try Fixtures.makeRAWDocument(rawDevelopment: RAWDevelopment(exposureEV: 0.9))
    let loader = PreviewSourceLoader(source: document.source)
    let mounted = Mounted(document, loader: loader, analyze: { request in
      await requests.record(request)
      return nil
    })
    defer { mounted.close() }

    // Each preview source the loader publishes, as the layouts see them.
    var published: [PreviewSource] = []
    func notePublished() {
      if let previewSource = loader.previewSource, published.last != previewSource {
        published.append(previewSource)
      }
    }

    try await mounted.wait(
      until: {
        notePublished()
        return mounted.canvas?.accessibilityValue() != nil && mounted.model.developedPreview != nil
      },
      "The editor did not show the RAW photo"
    )
    let first = try #require(mounted.model.developedPreview)
    #expect(first.rawDevelopment == RAWDevelopment(exposureEV: 0.9), "The first pixels are the document's development.")
    #expect(published == [first.previewSource], "The shooting settings were developed first.")
    let canvas = try #require(mounted.canvas)

    mounted.model.commit(.slider(.exposure, -50), to: mounted.host.binding)
    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.rawDevelopment == RAWDevelopment(exposureEV: -0.9))
    #expect(
      mounted.model.canvasFeature(of: mounted.host.document, previewSource: loader.previewSource)
        .pendingDevelopmentExposure == Double(Float(-0.9) - Float(0.9)),
      "Until the RAW is developed again, the canvas approximates the write."
    )

    try await mounted.wait(
      until: {
        notePublished()
        return mounted.model.developedPreview?.rawDevelopment == RAWDevelopment(exposureEV: -0.9)
          && requests.requests.last?.previewSource == loader.previewSource
      },
      "The RAW was not developed again for the write"
    )
    try await mounted.settle()
    notePublished()
    #expect(published.count == 2, "The write is developed once.")
    #expect(mounted.model.developedPreview?.previewSource == loader.previewSource)
    #expect(mounted.canvas === canvas, "The canvas keeps its view, and with it its zoom.")
    #expect(
      mounted.model.canvasFeature(of: mounted.host.document, previewSource: loader.previewSource)
        == mounted.host.document.feature,
      "Nothing is approximated once the pixels are developed."
    )
    #expect(requests.requests.last?.feature == mounted.host.document.feature, "The histogram measures the developed pixels.")
    #expect(mounted.host.writes == 1)
  }

  /// One Command-Z is one undo action of the window, so it takes back one
  /// Exposure write on a RAW photo, development and all, and the editor
  /// develops the restored development.
  @Test func `The window's undo of an Exposure write on a RAW photo restores its development and develops it again`() async throws {
    let document = try Fixtures.makeRAWDocument()
    let loader = PreviewSourceLoader(source: document.source)
    let mounted = Mounted(document, loader: loader)
    defer { mounted.close() }
    let undoManager = UndoManager()
    mounted.host.undoManager = undoManager
    func waitForPixels(of development: RAWDevelopment, _ comment: Comment) async throws {
      try await mounted.wait(
        until: {
          mounted.model.developedPreview?.rawDevelopment == development
            && mounted.model.developedPreview?.previewSource == loader.previewSource
        },
        comment
      )
    }
    _ = try await mounted.drawnCanvas()
    try await waitForPixels(of: RAWDevelopment(), "The RAW photo was not developed")

    mounted.model.commit(.slider(.exposure, 50), to: mounted.host.binding)
    try await waitForPixels(of: RAWDevelopment(exposureEV: 0.9), "The write was not developed")
    try #require(undoManager.groupingLevel == 0, "The write's undo group is still open")

    undoManager.undo()
    #expect(mounted.host.document.rawDevelopment == RAWDevelopment(), "One undo takes back the Exposure write.")
    #expect(mounted.host.document.feature == document.feature)
    try await waitForPixels(of: RAWDevelopment(), "The undo was not developed")
    #expect(undoManager.canRedo)

    undoManager.redo()
    #expect(mounted.host.document.rawDevelopment == RAWDevelopment(exposureEV: 0.9))
    try await waitForPixels(of: RAWDevelopment(exposureEV: 0.9), "The redo was not developed")
    #expect(mounted.host.writes == 3, "The write, its undo and its redo.")
  }

  /// The editor asks the loader for the document's development only, so the
  /// values of an Exposure drag on a RAW photo develop nothing: the canvas
  /// approximates them, and the write develops the RAW once.
  @Test func `An Exposure drag on a RAW photo develops nothing until it is written, and the write develops once`() async throws {
    let document = try Fixtures.makeRAWDocument()
    let loader = PreviewSourceLoader(source: document.source)
    let mounted = Mounted(document, loader: loader)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.model.developedPreview?.previewSource == loader.previewSource },
      "The RAW photo was not developed"
    )
    let asShot = try #require(loader.previewSource)

    // This RAW develops in about 15 ms, so a development asked for any
    // value would be published while the window settles.
    for value in [10.0, 25, 40, 50] {
      mounted.model.preview(.slider(.exposure, value), in: mounted.host.binding)
      try await mounted.settle()
      #expect(loader.previewSource == asShot, "The drag's value \(value) developed the RAW.")
    }
    #expect(mounted.host.writes == 0)
    #expect(
      mounted.model.canvasFeature(of: mounted.host.document, previewSource: asShot).pendingDevelopmentExposure
        == Double(Float(0.9))
    )

    var published: [PreviewSource] = []
    mounted.model.commit(.slider(.exposure, 50), to: mounted.host.binding)
    try await mounted.wait(
      until: {
        if let previewSource = loader.previewSource, previewSource != asShot, published.last != previewSource {
          published.append(previewSource)
        }
        return mounted.model.developedPreview?.rawDevelopment == RAWDevelopment(exposureEV: 0.9)
          && mounted.model.developedPreview?.previewSource == loader.previewSource
      },
      "The write was not developed"
    )
    try await mounted.settle()
    #expect(loader.previewSource == published.last)
    #expect(published.count == 1, "The write is developed once.")
    #expect(mounted.host.writes == 1)
  }

  /// A write that replaces another before the RAW is developed for the first,
  /// here one right after it, ends on its own development, recorded for the
  /// pixels shown, and nothing approximated.
  @Test func `A second Exposure write before the first is developed ends on the second development`() async throws {
    let document = try Fixtures.makeRAWDocument()
    let loader = PreviewSourceLoader(source: document.source)
    let mounted = Mounted(document, loader: loader)
    defer { mounted.close() }
    _ = try await mounted.drawnCanvas()
    try await mounted.wait(
      until: { mounted.model.developedPreview?.previewSource == loader.previewSource },
      "The RAW photo was not developed"
    )

    mounted.model.commit(.slider(.exposure, 50), to: mounted.host.binding)
    // The editor's request for the first write starts with this update.
    mounted.hostingView.layoutSubtreeIfNeeded()
    mounted.model.commit(.slider(.exposure, -50), to: mounted.host.binding)
    try await mounted.wait(
      until: {
        mounted.model.developedPreview?.rawDevelopment == RAWDevelopment(exposureEV: -0.9)
          && mounted.model.developedPreview?.previewSource == loader.previewSource
      },
      "The second write was not developed"
    )
    try await mounted.settle()
    #expect(mounted.model.developedPreview?.previewSource == loader.previewSource)
    #expect(mounted.model.developedPreview?.rawDevelopment == RAWDevelopment(exposureEV: -0.9))
    #expect(
      mounted.model.canvasFeature(of: mounted.host.document, previewSource: loader.previewSource)
        == mounted.host.document.feature,
      "Nothing is approximated once the second write is developed."
    )
    #expect(mounted.host.writes == 2)
  }

  /// A swatch shows its preset over the thumbnail of the photo as developed,
  /// so a RAW photo's new development renders the swatches again. The model's
  /// calculations record each exposure they render; only the preset's swatch
  /// renders this one.
  @Test func `A RAW photo's swatches render again over its new development`() async throws {
    let rendered = OSAllocatedUnfairLock<[Double]>(initialState: [])
    func renders() -> Int {
      rendered.withLock { $0.filter { $0 == 0.25 }.count }
    }
    let document = try Fixtures.makeRAWDocument()
    let loader = PreviewSourceLoader(source: document.source)
    let brighter = FilterFeature(name: "Brighter", id: "brighter", effects: [AnyImageEffect(ExposureFeature(ev: 0.25))])
    let mounted = Mounted(
      document,
      loader: loader,
      filterGroups: [FilterGroup(title: "C", name: "Color", color: .gray, filters: [brighter])],
      adjustmentRendering: Self.recordingExposures(into: rendered)
    )
    defer { mounted.close() }
    try await mounted.wait(
      until: { renders() > 0 && mounted.model.developedPreview?.previewSource == loader.previewSource },
      "The swatch did not render its preset"
    )
    try await mounted.settle()
    let asShotRenders = renders()

    mounted.model.commit(.slider(.exposure, 50), to: mounted.host.binding)
    try await mounted.wait(
      until: {
        mounted.model.developedPreview?.rawDevelopment == RAWDevelopment(exposureEV: 0.9)
          && mounted.model.developedPreview?.previewSource == loader.previewSource
          && renders() > asShotRenders
      },
      "The swatch did not render over the new development"
    )
  }
}
