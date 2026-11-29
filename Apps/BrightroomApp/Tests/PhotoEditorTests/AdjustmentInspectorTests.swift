import AppKit
import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import Metal
import Observation
import SwiftUI
import Testing

@testable import PhotoEditor

/// The editor's inspector: what its cards compare, how its rows read their
/// values, which layout Color Grading opens in, and, hosted in a window off
/// every screen, which controls its Light, Color and Effects cards show, how
/// its sliders and grading wheels reach the editor model, how its cards are
/// laid out, and how its headers, the Color Grading group and its footer
/// respond.
@MainActor
@Suite(
  .serialized,
  .enabled(if: MTLCreateSystemDefaultDevice() != nil),
  .enabled(if: hasActiveDisplay(), "Window tests need a display that can draw")
)
struct AdjustmentInspectorTests {

  private typealias Section = AdjustmentSection
  typealias Host = PhotoEditorWindowTests.Host

  /// Shows the inspector over the window's document, and reports the
  /// document's changes to the model as the editor does.
  struct InspectorHost: View {
    let host: Host
    let model: PhotoEditorModel
    let isLoaded: Bool

    var body: some View {
      AdjustmentInspector(
        model: model,
        document: host.binding,
        isLoaded: isLoaded
      )
      .onChange(of: host.document) { old, new in
        model.documentDidChange(from: old, to: new)
      }
    }
  }

  /// Shows the inspector over the first window document, then, once
  /// `showsSecond` is on, over the second: another document of the same
  /// image, bound while the editor keeps its identity.
  struct SwitchingHost: View {

    @MainActor
    @Observable
    final class Selection {
      var showsSecond = false
    }

    let first: Host
    let second: Host
    let selection: Selection
    let model: PhotoEditorModel

    var body: some View {
      let host = selection.showsSecond ? second : first
      AdjustmentInspector(
        model: model,
        document: host.binding,
        isLoaded: true
      )
      .onChange(of: host.document) { old, new in
        model.documentDidChange(from: old, to: new)
      }
    }
  }

  /// The inspector hosted in a 330 × 1600 window, tall enough to lay out
  /// every card, ordered in far off every screen, so SwiftUI handles clicks
  /// in it.
  @MainActor
  final class Mounted: WindowFixture {

    let host: Host
    let model: PhotoEditorModel
    let window: NSWindow
    let hostingView: NSView

    /// The inspector over a window document of `document`.
    convenience init(_ document: ImageEditorDocument, isLoaded: Bool = true) {
      let host = Host(document)
      let model = AdjustmentInspectorTests.model(editing: document)
      self.init(
        host: host,
        model: model,
        rootView: InspectorHost(host: host, model: model, isLoaded: isLoaded)
      )
    }

    init(host: Host, model: PhotoEditorModel, rootView: some View) {
      self.host = host
      self.model = model
      hostingView = NSHostingView(rootView: rootView)
      window = Self.makeWindow(
        showing: hostingView,
        size: CGSize(width: 330, height: 1600),
        receivesClicks: true
      )
    }

    /// The buttons the inspector shows as `NSButton`s, pull-downs aside.
    /// SwiftUI backs a borderless button with one, and draws the bordered
    /// ones itself.
    var borderlessButtons: [NSButton] {
      Self.all(NSButton.self, in: hostingView).filter { ($0 is NSPopUpButton) == false }
    }

    /// The footer's section menu: SwiftUI backs a menu with an
    /// `NSPopUpButton`.
    var sectionMenu: NSPopUpButton? {
      Self.all(NSPopUpButton.self, in: hostingView).first
    }

    /// One arrow-key step on `slider`, from key-down to key-up: an operation
    /// of its own.
    func step(_ slider: AdjustmentSlider.Control, by direction: Double) throws {
      slider.step(by: direction, modifiers: [])
      slider.keyUp(with: try keyUp())
    }
  }

  /// The model of an editor that opens `document`; it never analyses.
  static func model(editing document: ImageEditorDocument) -> PhotoEditorModel {
    PhotoEditorModel(documentAtStart: document, analyze: { _ in nil })
  }

  private static func document(
    _ change: (inout ImageEditorFeature) -> Void = { _ in }
  ) throws -> ImageEditorDocument {
    var feature = Fixtures.plain
    change(&feature)
    return try Fixtures.makeDocument(feature: feature)
  }

  // MARK: - Values

  @Test func `A card compares what it shows, not its closures`() {
    let shown = Section.light.members(of: PhotoEdit(feature: Fixtures.exposure(0.9)))

    func card(
      members: PhotoEdit = shown,
      switchState: Section.SwitchState? = .on,
      isExpanded: Bool = true,
      canReset: Bool = true,
      isLoaded: Bool = true,
      onReset: @escaping () -> Void = {}
    ) -> AdjustmentCard<EmptyView> {
      AdjustmentCard(
        section: .light,
        members: members,
        switchState: switchState,
        isExpanded: isExpanded,
        canReset: canReset,
        isLoaded: isLoaded,
        onToggleExpanded: {},
        onSetSwitch: { _ in },
        onReset: onReset
      ) {
        EmptyView()
      }
    }

    #expect(card() == card(onReset: { Issue.record("A comparison called a closure") }))
    #expect(card() != card(members: Section.light.members(of: PhotoEdit(feature: Fixtures.exposure(0.5)))))
    #expect(
      card() != card(members: PhotoEdit(feature: shown.feature, rawDevelopment: RAWDevelopment(exposureEV: 0.9))),
      "A RAW photo's development is part of what the card shows."
    )
    #expect(card() != card(switchState: .off))
    #expect(card() != card(switchState: nil))
    #expect(card() != card(isExpanded: false))
    #expect(card() != card(canReset: false))
    #expect(card() != card(isLoaded: false))
  }

  @Test func `A row reads its value in its unit, in whole numbers`() {
    typealias Unit = Section.Unit

    #expect(Unit.percent.text(for: 12).contains("12"))
    #expect(Unit.percent.text(for: 12).contains("%"))
    #expect(Unit.number.text(for: 12.4) == Unit.number.text(for: 12))
    #expect(Unit.percent.text(for: 11.6) == Unit.percent.text(for: 12))

    // Not "-0".
    #expect(Unit.number.text(for: -0.4) == Unit.number.text(for: 0))
    #expect(Unit.percent.text(for: -0.4) == Unit.percent.text(for: 0))
  }

  @Test func `Color Grading opens in Global only when the global correction alone is set`() {
    let tint = ColorGradingFeature.Correction(hue: 30, saturation: 40)

    #expect(ColorGradingControls.initialMode(for: .init()) == .threeWay)
    #expect(ColorGradingControls.initialMode(for: .init(global: tint)) == .global)
    #expect(ColorGradingControls.initialMode(for: .init(shadows: tint)) == .threeWay)
    #expect(ColorGradingControls.initialMode(for: .init(midtones: .init(luminance: 10), global: tint)) == .threeWay)
    #expect(ColorGradingControls.initialMode(for: .init(global: tint, blending: 70)) == .threeWay)
  }

  // MARK: - Hosted

  @Test func `Mounting writes nothing, and the open cards show the document's values`() async throws {
    let mounted = Mounted(try Self.document { $0.effects.exposure = ExposureFeature(ev: 0.9) })
    defer { mounted.close() }

    let exposure = try await mounted.slider("image-editor.adjust.exposure")

    // Light and Color are open, with the Color Grading group closed, as the
    // document has no grading; Effects, without values, is closed.
    let identifiers = Set(mounted.sliders.keys)
    let expected = [
      Adjustment.exposure, .contrast, .highlights, .shadows, .whites, .blacks,
      .warmth, .tint, .vibrance, .saturation,
    ]
    .map(\.accessibilityIdentifier)
    #expect(identifiers == Set(expected))
    #expect(exposure.doubleValue == 50)
    #expect(exposure.isEnabled)
    #expect(mounted.host.writes == 0)
  }

  @Test func `The sliders stay disabled until the image has loaded`() async throws {
    let mounted = Mounted(try Self.document(), isLoaded: false)
    defer { mounted.close() }

    _ = try await mounted.slider("image-editor.adjust.exposure")

    #expect(mounted.sliders.isEmpty == false)
    #expect(mounted.sliders.filter { $0.value.isEnabled }.keys.sorted() == [])
  }

  /// Every card and the Color Grading group open: Lightroom's controls, in
  /// its order from the top, and no Brightness or Blur.
  @Test func `The open cards show Light's, Color's and Effects' controls, from the top in Lightroom's order`() async throws {
    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    _ = try await mounted.slider("image-editor.adjust.exposure")
    mounted.model.toggleExpansion(of: .effects)
    mounted.model.toggleColorGradingExpansion()
    _ = try await mounted.slider("image-editor.grain.roughness")
    _ = try await mounted.slider("image-editor.grading.balance")

    let light = [Adjustment.exposure, .contrast, .highlights, .shadows, .whites, .blacks]
      .map(\.accessibilityIdentifier)
    let color =
      [Adjustment.warmth, .tint, .vibrance, .saturation].map(\.accessibilityIdentifier)
      + [
        "image-editor.grading.shadows.luminance",
        "image-editor.grading.midtones.luminance",
        "image-editor.grading.highlights.luminance",
        "image-editor.grading.blending",
        "image-editor.grading.balance",
      ]
    let effects =
      [Adjustment.texture, .clarity, .dehaze, .vignette].map(\.accessibilityIdentifier)
      + ["image-editor.grain.amount", "image-editor.grain.size", "image-editor.grain.roughness"]
    #expect(Set(mounted.sliders.keys) == Set(light + color + effects))

    // Window coordinates run up, so each row stands above the next. The
    // luminance sliders under the 3-Way wheels share a row, which the
    // shadows one stands for.
    func top(_ identifier: String) throws -> CGFloat {
      let slider = try #require(mounted.sliders[identifier])
      return slider.convert(slider.bounds, to: nil).maxY
    }
    let sharingRow: Set = [
      "image-editor.grading.midtones.luminance",
      "image-editor.grading.highlights.luminance",
    ]
    let rows = (light + color + effects).filter { sharingRow.contains($0) == false }
    for (upper, lower) in zip(rows, rows.dropFirst()) {
      #expect(try top(upper) > top(lower), "\(upper) is not above \(lower)")
    }
    #expect(mounted.host.writes == 0)
  }

  @Test func `The Color Grading group expands and collapses within the Color card, also by a click anywhere in its header row`() async throws {
    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    let saturation = try await mounted.slider("image-editor.adjust.saturation")
    #expect(mounted.model.isColorGradingExpanded == false)
    #expect(mounted.sliders["image-editor.grading.blending"] == nil)

    // The 24-point header stands 4 points under the Saturation slider's
    // 20-point row, the Color card's last row. The slider itself is shorter
    // and centred in that row, so the row is measured from the slider's
    // middle. Each click is a point inside an edge of the header, past the
    // title's text.
    let row = saturation.convert(saturation.bounds, to: nil)
    let headerMidY = row.midY - 10 - 4 - 12
    let x = row.minX + 150

    try mounted.click(at: CGPoint(x: x, y: headerMidY + 11))
    try await mounted.wait(
      until: { mounted.sliders["image-editor.grading.blending"] != nil },
      "A click at the top of the header did not expand the group"
    )
    #expect(mounted.model.isColorGradingExpanded)
    #expect(mounted.sliders["image-editor.grading.shadows.luminance"] != nil, "The group opens in 3-Way.")

    try mounted.click(at: CGPoint(x: x, y: headerMidY - 11))
    try await mounted.wait(
      until: { mounted.sliders["image-editor.grading.blending"] == nil },
      "A click at the bottom of the header did not collapse the group"
    )
    #expect(mounted.model.isColorGradingExpanded == false)
    #expect(mounted.model.expandedSections.contains(.color), "The Color card stays open.")
    #expect(mounted.host.writes == 0)
  }

  @Test func `Whites, Vibrance and Dehaze write their members in one step each, and Blacks its amount with its own sign`() async throws {
    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    let whites = try await mounted.slider("image-editor.adjust.whites")
    let blacks = try await mounted.slider("image-editor.adjust.blacks")
    let vibrance = try await mounted.slider("image-editor.adjust.vibrance")
    mounted.model.toggleExpansion(of: .effects)
    let dehaze = try await mounted.slider("image-editor.adjust.dehaze")

    try mounted.step(whites, by: 1)
    #expect(mounted.host.writes == 1)
    try mounted.step(blacks, by: 1)
    #expect(mounted.host.writes == 2)
    try mounted.step(vibrance, by: -1)
    #expect(mounted.host.writes == 3)
    try mounted.step(dehaze, by: 1)
    #expect(mounted.host.writes == 4)

    let effects = mounted.host.document.feature.effects
    #expect(effects.whites == WhitesFeature(amount: 1))
    #expect(effects.blacks == BlacksFeature(amount: 1), "A step up lifts the blacks.")
    #expect(effects.vibrance == VibranceFeature(amount: -1))
    #expect(effects.dehaze == DehazeFeature(amount: 1))
    try await mounted.wait(
      until: { blacks.doubleValue == 1 && dehaze.doubleValue == 1 },
      "The sliders do not show the writes"
    )
  }

  @Test func `The sliders are mini, 13 points inside their card, in rows 40 points apart`() async throws {
    let tint = ColorGradingFeature.Correction(hue: 30, saturation: 40)
    let mounted = Mounted(try Self.document { $0.effects.colorGrading = .init(shadows: tint) })
    defer { mounted.close() }
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    let contrast = try await mounted.slider("image-editor.adjust.contrast")
    _ = try await mounted.slider("image-editor.grading.shadows.luminance")

    #expect(mounted.sliders.values.allSatisfy { $0.controlSize == .mini })

    // The column pads its cards by 12 points, and window coordinates run
    // up. A row is a 16-point title over a 20-point slider, 4 from the next.
    let exposureFrame = exposure.convert(exposure.bounds, to: nil)
    let contrastFrame = contrast.convert(contrast.bounds, to: nil)
    let inset: CGFloat = 12 + 13
    #expect(exposureFrame.minX == inset)
    #expect(exposureFrame.width == mounted.window.frame.width - 2 * inset)
    #expect(exposureFrame.midY - contrastFrame.midY == 40)
  }

  @Test func `A click anywhere in a card's header row collapses or expands it`() async throws {
    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    #expect(mounted.model.expandedSections.contains(.light))

    // Light's 24-point header stands 8 points above its first row, a
    // 16-point title over the Exposure slider's 20-point row. Each click is
    // a point inside an edge of the header, past the title's text.
    let row = exposure.convert(exposure.bounds, to: nil)
    let headerMidY = row.midY + 10 + 16 + 8 + 12
    let x = row.minX + 100

    try mounted.click(at: CGPoint(x: x, y: headerMidY + 11))
    try await mounted.wait(
      until: { mounted.model.expandedSections.contains(.light) == false },
      "A click at the top of the header did not collapse the card"
    )
    try mounted.click(at: CGPoint(x: x, y: headerMidY - 11))
    try await mounted.wait(
      until: { mounted.model.expandedSections.contains(.light) },
      "A click at the bottom of the header did not expand the card"
    )
    #expect(mounted.host.writes == 0)
  }

  @Test func `Color Grading's reset button takes a 24-point square`() async throws {
    let tint = ColorGradingFeature.Correction(hue: 30, saturation: 40)
    let mounted = Mounted(try Self.document { $0.effects.colorGrading = .init(shadows: tint) })
    defer { mounted.close() }
    _ = try await mounted.slider("image-editor.grading.shadows.luminance")

    let buttons = mounted.borderlessButtons
    try #require(buttons.isEmpty == false, "SwiftUI backed no button with an NSButton")
    #expect(buttons.allSatisfy { $0.frame.size == CGSize(width: 24, height: 24) })
  }

  @Test func `The footer's section menu is enabled exactly while a section can be reset`() async throws {
    let unloaded = Mounted(try Self.document { $0.effects.exposure = ExposureFeature(ev: 0.9) }, isLoaded: false)
    defer { unloaded.close() }
    _ = try await unloaded.slider("image-editor.adjust.exposure")
    #expect(try #require(unloaded.sectionMenu).isEnabled == false)

    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    _ = try await mounted.slider("image-editor.adjust.exposure")
    let menu = try #require(mounted.sectionMenu)
    #expect(menu.isEnabled == false, "Nothing is there to reset.")

    mounted.host.document.feature.effects.exposure = ExposureFeature(ev: 0.9)
    try await mounted.wait(until: { menu.isEnabled }, "The menu stayed disabled with a value to reset")

    // Only kept values, in a section switched off.
    mounted.model.setSection(.light, isOn: false, in: mounted.host.binding)
    try await mounted.wait(
      until: { mounted.model.switchState(of: .light, in: mounted.host.document) == .off },
      "Light is not switched off"
    )
    #expect(menu.isEnabled)

    mounted.model.resetSection(.light, in: mounted.host.binding)
    try await mounted.wait(until: { menu.isEnabled == false }, "The menu stayed enabled with nothing to reset")

    // Brightness, which no section has, gives Reset something to reset but
    // the menu no item to enable.
    mounted.host.document.feature.effects.brightness = BrightnessFeature(value: 0.1)
    mounted.host.document.feature.effects.exposure = ExposureFeature(ev: 0.9)
    try await mounted.wait(until: { menu.isEnabled }, "The menu stayed disabled with a value to reset")
    mounted.model.resetSection(.light, in: mounted.host.binding)
    try await mounted.wait(until: { menu.isEnabled == false }, "Brightness alone enabled the menu")
    #expect(mounted.model.canResetAdjustments(in: mounted.host.document))
  }

  @Test func `A key step on a slider previews its value, and the key-up writes it once`() async throws {
    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    let exposure = try await mounted.slider("image-editor.adjust.exposure")

    exposure.step(by: 1, modifiers: [])
    let shown = mounted.model.displayedFeature(of: mounted.host.document).effects.exposure?.ev
    #expect(abs((shown ?? 0) - 0.018) < 1e-9)
    #expect(mounted.host.writes == 0)

    exposure.keyUp(with: try mounted.keyUp())
    #expect(mounted.host.writes == 1)
    let written = mounted.host.document.feature.effects.exposure?.ev
    #expect(abs((written ?? 0) - 0.018) < 1e-9)
  }

  @Test func `A key held across the window's change writes nothing from before it`() async throws {
    let mounted = Mounted(try Self.document { $0.effects.exposure = ExposureFeature(ev: 0.36) })
    defer { mounted.close() }
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    #expect(exposure.doubleValue == 20)

    // A held arrow's repeats, each shown before the next.
    for step in 1...10 {
      exposure.step(by: 1, modifiers: [])
      try await mounted.wait(
        until: { exposure.shownValue == Double(20 + step) },
        "The row does not show the step"
      )
    }

    // The window's undo, say, while the arrow is still down.
    mounted.host.document.feature.effects.exposure = nil
    try await mounted.wait(until: { exposure.shownValue == 0 }, "The row does not show the window's change")
    exposure.step(by: 1, modifiers: [])
    exposure.keyUp(with: try mounted.keyUp())
    #expect(mounted.host.writes == 0)
    #expect(mounted.host.document.feature.effects.exposure == nil)
    #expect(exposure.doubleValue == 0, "The knob shows the window's change.")

    // The next press is an operation of its own, and the knob follows its
    // write.
    try mounted.step(exposure, by: 1)
    #expect(mounted.host.writes == 1)
    let written = mounted.host.document.feature.effects.exposure?.ev
    #expect(abs((written ?? 0) - 0.018) < 1e-9)
    try await mounted.wait(until: { exposure.doubleValue == 1 }, "The knob does not show the write")
  }

  @Test func `Collapsing a card during a key step writes the step on the next turn`() async throws {
    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    _ = mounted.window.makeFirstResponder(exposure)

    // The arrow is still down when the card's rows leave the window.
    exposure.step(by: 1, modifiers: [])
    mounted.model.toggleExpansion(of: .light)
    try await mounted.wait(until: { exposure.window == nil }, "The Exposure slider stayed in the window")
    try await mounted.wait(until: { mounted.host.writes == 1 }, "Leaving the window did not end the key step")
    let written = mounted.host.document.feature.effects.exposure?.ev
    #expect(abs((written ?? 0) - 0.018) < 1e-9)
  }

  @Test func `Double-clicking a knob in a switched-off section resets it in one write`() async throws {
    let mounted = Mounted(try Self.document {
      $0.effects.exposure = ExposureFeature(ev: 0.9)
      $0.effects.contrast = ContrastFeature(value: 0.2)
    })
    defer { mounted.close() }
    let exposure = try await mounted.slider("image-editor.adjust.exposure")
    mounted.model.setSection(.light, isOn: false, in: mounted.host.binding)
    try await mounted.wait(
      until: { mounted.model.switchState(of: .light, in: mounted.host.document) == .off },
      "Light is not switched off"
    )
    let switchedOff = mounted.host.document.feature
    #expect(mounted.host.writes == 1)

    let cell = try #require(exposure.cell as? NSSliderCell)
    let knob = cell.knobRect(flipped: exposure.isFlipped)
    let knobCenter = exposure.convert(CGPoint(x: knob.midX, y: knob.midY), to: nil)
    for clickCount in [1, 2] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown,
          location: knobCenter,
          modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: mounted.window.windowNumber,
          context: nil,
          eventNumber: 0,
          clickCount: clickCount,
          pressure: 1
        )
      )
      exposure.mouseDown(with: event)
      if clickCount == 1 {
        // The first click moves nothing, so Light stays off.
        #expect(mounted.host.writes == 1)
        #expect(mounted.model.switchState(of: .light, in: mounted.host.document) == .off)
      }
    }

    #expect(mounted.host.writes == 2)
    #expect(mounted.host.document.feature.effects.exposure == nil)
    #expect(mounted.host.document.feature.effects.contrast == ContrastFeature(value: 0.2))
    var undone = mounted.host.document
    undone.undo()
    #expect(undone.feature == switchedOff, "One undo returns to before the double-click.")
  }

  @Test func `Grain's Size and Roughness wait for an amount of grain`() async throws {
    let mounted = Mounted(try Self.document())
    defer { mounted.close() }
    mounted.model.toggleExpansion(of: .effects)

    let amount = try await mounted.slider("image-editor.grain.amount")
    let size = try await mounted.slider("image-editor.grain.size")
    let roughness = try await mounted.slider("image-editor.grain.roughness")
    #expect(amount.isEnabled)
    #expect(size.isEnabled == false)
    #expect(roughness.isEnabled == false)
    #expect(size.doubleValue == 25)
    #expect(roughness.doubleValue == 50)

    try mounted.step(amount, by: 1)
    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.feature.effects.grain == .init(amount: 1))

    try await mounted.wait(
      until: { size.isEnabled && roughness.isEnabled },
      "Size and roughness stayed disabled with an amount"
    )
  }

  @Test func `A switched-off section shows the values it keeps, and a slider in it switches it on`() async throws {
    let mounted = Mounted(try Self.document { $0.effects.exposure = ExposureFeature(ev: 0.9) })
    defer { mounted.close() }
    let exposure = try await mounted.slider("image-editor.adjust.exposure")

    mounted.model.setSection(.light, isOn: false, in: mounted.host.binding)
    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.feature.effects.exposure == nil)

    try await mounted.wait(
      until: { mounted.model.switchState(of: .light, in: mounted.host.document) == .off },
      "Light is not switched off"
    )
    #expect(exposure.doubleValue == 50)

    try mounted.step(exposure, by: 1)
    #expect(mounted.host.writes == 2)
    let written = mounted.host.document.feature.effects.exposure?.ev
    #expect(abs((written ?? 0) - 0.918) < 1e-9)
    #expect(mounted.model.switchState(of: .light, in: mounted.host.document) == .on)
  }

  @Test func `After the window binds another document of the same image, the controls write to it`() async throws {
    let image = try Fixtures.makeImage()
    let first = Host(EditingDocument(source: image, feature: Fixtures.plain))
    var secondFeature = Fixtures.plain
    secondFeature.effects.whiteBalance = WhiteBalanceFeature(temperature: 900)
    let second = Host(EditingDocument(source: image, feature: secondFeature))
    let selection = SwitchingHost.Selection()
    let model = Self.model(editing: first.document)
    let mounted = Mounted(
      host: first,
      model: model,
      rootView: SwitchingHost(first: first, second: second, selection: selection, model: model)
    )
    defer { mounted.close() }
    let warmth = try await mounted.slider("image-editor.adjust.warmth")
    let exposure = try await mounted.slider("image-editor.adjust.exposure")

    selection.showsSecond = true
    try await mounted.wait(
      until: { warmth.doubleValue == 30 },
      "The inspector does not show the second document"
    )

    // Light is the same in both documents, so its card kept its body.
    try mounted.step(exposure, by: 1)
    #expect(first.writes == 0)
    #expect(first.document.feature.effects.exposure == nil)
    #expect(second.writes == 1)
    let written = second.document.feature.effects.exposure?.ev
    #expect(abs((written ?? 0) - 0.018) < 1e-9)
  }

  @Test func `The 3-Way grading's sliders edit their range and the blending`() async throws {
    let tint = ColorGradingFeature.Correction(hue: 30, saturation: 40)
    let mounted = Mounted(try Self.document { $0.effects.colorGrading = .init(shadows: tint) })
    defer { mounted.close() }

    // A grading opens the Color Grading group, in 3-Way.
    let shadows = try await mounted.slider("image-editor.grading.shadows.luminance")
    let blending = try await mounted.slider("image-editor.grading.blending")
    #expect(mounted.sliders["image-editor.grading.midtones.luminance"] != nil)
    #expect(mounted.sliders["image-editor.grading.highlights.luminance"] != nil)
    #expect(mounted.sliders["image-editor.grading.balance"] != nil)
    #expect(mounted.sliders["image-editor.grading.global.luminance"] == nil)
    #expect(blending.doubleValue == 50)

    try mounted.step(shadows, by: 1)
    #expect(mounted.host.writes == 1)
    let afterShadows = mounted.host.document.feature.effects.colorGrading
    #expect(afterShadows == .init(shadows: .init(hue: 30, saturation: 40, luminance: 1)))

    // The card follows the write before the next control reads it.
    try await mounted.wait(
      until: { shadows.doubleValue == 1 },
      "The shadows luminance does not show the write"
    )
    try mounted.step(blending, by: -1)
    #expect(mounted.host.writes == 2)
    #expect(
      mounted.host.document.feature.effects.colorGrading
        == .init(shadows: .init(hue: 30, saturation: 40, luminance: 1), blending: 49)
    )
  }

  @Test func `A global-only grading opens in Global`() async throws {
    let tint = ColorGradingFeature.Correction(hue: 30, saturation: 40, luminance: -20)
    let mounted = Mounted(try Self.document { $0.effects.colorGrading = .init(global: tint) })
    defer { mounted.close() }

    let luminance = try await mounted.slider("image-editor.grading.global.luminance")
    #expect(luminance.doubleValue == -20)
    #expect(mounted.sliders["image-editor.grading.shadows.luminance"] == nil)
    #expect(mounted.sliders["image-editor.grading.blending"] == nil)

    try mounted.step(luminance, by: 1)
    #expect(mounted.host.writes == 1)
    #expect(
      mounted.host.document.feature.effects.colorGrading
        == .init(global: .init(hue: 30, saturation: 40, luminance: -19))
    )
  }

  @Test func `A wheel drag that collapsing the group cuts short is written once, and the next grading operation writes`() async throws {
    let tint = ColorGradingFeature.Correction(hue: 30, saturation: 40)
    let mounted = Mounted(try Self.document { $0.effects.colorGrading = .init(shadows: tint) })
    defer { mounted.close() }
    let wheel = try await mounted.wheelFrame(aboveLuminanceSlider: "image-editor.grading.shadows.luminance")
    let luminance = try await mounted.slider("image-editor.grading.shadows.luminance")

    // The press grabs the shadows puck, and the drag moves it 10 points.
    let puck = Mounted.puck(of: tint, inWheelAt: wheel)
    let dragged = CGPoint(x: puck.x + 10, y: puck.y)
    try mounted.mouse(.leftMouseDown, at: puck)
    try mounted.mouse(.leftMouseDragged, at: dragged)
    try await mounted.wait(
      until: { mounted.model.displayedFeature(of: mounted.host.document).effects.colorGrading?.shadows != tint },
      "The drag shows nothing"
    )
    let shown = mounted.model.displayedFeature(of: mounted.host.document).effects.colorGrading
    #expect(mounted.host.writes == 0)

    // The group's controls leave the window before the mouse-up, which
    // SwiftUI then never reports.
    mounted.model.toggleColorGradingExpansion()
    try await mounted.wait(until: { luminance.window == nil }, "The group's controls stayed in the window")
    try await mounted.wait(until: { mounted.host.writes == 1 }, "The cut-short drag was not written")
    #expect(mounted.host.document.feature.effects.colorGrading == shown)
    try mounted.mouse(.leftMouseUp, at: dragged)

    // Another action, then the shadows luminance: each writes once.
    mounted.model.resetSection(.color, in: mounted.host.binding)
    #expect(mounted.host.writes == 2)
    mounted.model.toggleColorGradingExpansion()
    let reshown = try await mounted.slider("image-editor.grading.shadows.luminance")
    try mounted.step(reshown, by: 1)
    #expect(mounted.host.writes == 3)
    #expect(mounted.host.document.feature.effects.colorGrading == .init(shadows: .init(luminance: 1)))
  }

  @Test func `A double-click on a wheel resets its range in one write`() async throws {
    let shadows = ColorGradingFeature.Correction(hue: 30, saturation: 40, luminance: 20)
    let midtones = ColorGradingFeature.Correction(hue: 200, saturation: 10)
    let mounted = Mounted(try Self.document { $0.effects.colorGrading = .init(shadows: shadows, midtones: midtones) })
    defer { mounted.close() }
    let wheel = try await mounted.wheelFrame(aboveLuminanceSlider: "image-editor.grading.shadows.luminance")
    let opened = mounted.host.document.feature

    // On the puck, so the first click moves nothing.
    let puck = Mounted.puck(of: shadows, inWheelAt: wheel)
    for clickCount in [1, 2] {
      try mounted.mouse(.leftMouseDown, at: puck, clickCount: clickCount)
      try mounted.mouse(.leftMouseUp, at: puck, clickCount: clickCount)
    }
    try await mounted.wait(until: { mounted.host.writes == 1 }, "The double-click did not reset the range")
    try await mounted.settle()

    #expect(mounted.host.writes == 1)
    #expect(mounted.host.document.feature.effects.colorGrading == .init(midtones: midtones))
    var undone = mounted.host.document
    undone.undo()
    #expect(undone.feature == opened, "One undo returns to before the double-click.")
  }
}
