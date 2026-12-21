import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import Testing

@testable import PhotoEditor

/// The inspector's sections, Lightroom's Light, Color and Effects cards: their
/// items, rows and axes, the members each owns, the switches that keep a
/// switched-off section's values, and the changes its controls make.
struct AdjustmentSectionTests {

  private typealias Section = AdjustmentSection
  private typealias Change = AdjustmentChange

  private static let imageSize = CGSize(width: 40, height: 20)

  /// The members of `ImageEditorFeature.Effects` that no section owns: the
  /// preset, which the filter strip selects, the effects the editor has no
  /// control for (brightness and the blur, which Lightroom has neither of,
  /// sharpen, unsharp mask and fade), and `custom`, which the editor never
  /// edits.
  private static let effectsNoSectionOwns: Set<String> = [
    "preset", "brightness", "sharpen", "unsharpMask", "gaussianBlur", "fade", "custom",
  ]

  /// The members of `ImageEditorFeature` itself that no section owns: the
  /// painted blur and the crop. Its `effects` are checked member by member.
  private static let featureMembersNoSectionOwns: Set<String> = ["localBlur", "crop"]

  /// A feature without values, over the whole image.
  private static var plain: ImageEditorFeature {
    ImageEditorFeature(crop: CropFeature(topLeftRect: CGRect(origin: .zero, size: imageSize), imageSize: imageSize))
  }

  /// A feature that sets every member, over a crop of part of the image.
  private static var full: ImageEditorFeature {
    let stroke = BrushMask.Stroke(
      stampCenters: [CGPoint(x: 10, y: 10)],
      brush: .init(diameter: 8, hardness: 1, opacity: 1)
    )
    return ImageEditorFeature(
      effects: .init(
        preset: FilterFeature(name: "Test", id: "test", effects: [AnyImageEffect(BrightnessFeature(value: 0.1))]),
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
      localBlur: LocalAdjustmentFeature(mask: .brush(BrushMask(strokes: [stroke]))) {
        GaussianBlurFeature(radius: .absolute(4))
      },
      crop: CropFeature(rect: CGRect(x: 4, y: 2, width: 20, height: 10)),
      vignette: VignetteFeature(value: 0.5)
    )
  }

  /// Every section's slider rows, with their section, in card order.
  private static var rows: [(section: Section, row: Section.Row)] {
    Section.allCases.flatMap { section in
      section.items.compactMap { item -> (section: Section, row: Section.Row)? in
        guard case .slider(let row) = item else {
          return nil
        }
        return (section, row)
      }
    }
  }

  /// The titles of `section`'s card as they read from top to bottom: each
  /// row's, the white balance row's, the Color Grading group's, and the
  /// grain sliders'.
  private static func titles(of section: Section) -> [String] {
    section.items.flatMap { item -> [String] in
      switch item {
      case .grayPoint:
        [Section.whiteBalanceTitle]
      case .slider(let row):
        [row.title]
      case .colorGrading:
        [Section.colorGradingTitle]
      case .grain:
        Section.grainAxes.map(\.title)
      }
    }
  }

  /// A range's bounds, its midpoint, and the points halfway from zero to each
  /// bound.
  private static func values(in range: ClosedRange<Double>) -> [Double] {
    [
      range.lowerBound,
      range.lowerBound / 2,
      (range.lowerBound + range.upperBound) / 2,
      range.upperBound / 2,
      range.upperBound,
    ]
  }

  /// `feature` without the members `section` owns, removed one by one.
  private static func removingMembers(
    of section: Section,
    from feature: ImageEditorFeature
  ) -> ImageEditorFeature {
    var feature = feature
    switch section {
    case .light:
      feature.effects.exposure = nil
      feature.effects.contrast = nil
      feature.effects.highlights = nil
      feature.effects.shadows = nil
      feature.effects.whites = nil
      feature.effects.blacks = nil
    case .color:
      feature.effects.whiteBalance = nil
      feature.effects.vibrance = nil
      feature.effects.saturation = nil
      feature.effects.colorGrading = nil
    case .effects:
      feature.effects.texture = nil
      feature.effects.clarity = nil
      feature.effects.dehaze = nil
      feature.vignette = nil
      feature.effects.grain = nil
    }
    return feature
  }

  /// The labels of `value`'s stored properties that hold something: an
  /// optional that is not nil, or a collection that is not empty.
  private static func setMembers(of value: Any) -> Set<String> {
    Set(
      Mirror(reflecting: value).children.compactMap { child -> String? in
        let member = Mirror(reflecting: child.value)
        switch member.displayStyle {
        case .optional, .collection:
          return member.children.isEmpty ? nil : child.label
        default:
          return nil
        }
      }
    )
  }

  /// The labels of all of `value`'s stored properties.
  private static func members(of value: Any) -> Set<String> {
    Set(Mirror(reflecting: value).children.compactMap(\.label))
  }

  // MARK: - Sections, rows and axes

  @Test func `The sections are Lightroom's Light, Color and Effects cards, in order`() {
    #expect(Section.allCases == [.light, .color, .effects])
    #expect(Section.allCases.map(\.title) == ["Light", "Color", "Effects"])
    #expect(Section.allCases.filter(\.isExpandedByDefault) == [.light, .color])
    #expect(
      Section.allCases.map(\.accessibilityIdentifier) == [
        "image-editor.section.light",
        "image-editor.section.color",
        "image-editor.section.effects",
      ]
    )
    #expect(Section.allCases.allSatisfy { $0.id == $0 })
  }

  /// The names and the order of Lightroom's Light, Color and Effects panels.
  /// Lightroom's Curve, its white balance presets, its Color Mixer, the
  /// Shadows, Midtones and Highlights views of its Color Grading, its Glow,
  /// and the vignette's Midpoint, Roundness, Feather and Highlights have no
  /// counterpart.
  @Test func `Each card's rows read as Lightroom's, in its order`() {
    #expect(Self.titles(of: .light) == ["Exposure", "Contrast", "Highlights", "Shadows", "Whites", "Blacks"])
    #expect(Self.titles(of: .color) == ["White Balance", "Temp", "Tint", "Vibrance", "Saturation", "Color Grading"])
    #expect(Self.titles(of: .effects) == ["Texture", "Clarity", "Dehaze", "Vignette", "Grain", "Size", "Roughness"])
  }

  @Test func `Each card's items are its controls, with their titles, tracks and units`() {
    #expect(
      Section.light.items == [
        .slider(.init(parameter: .exposure, title: "Exposure", track: .plain, unit: .percent)),
        .slider(.init(parameter: .contrast, title: "Contrast", track: .plain, unit: .percent)),
        .slider(.init(parameter: .highlights, title: "Highlights", track: .plain, unit: .percent)),
        .slider(.init(parameter: .shadows, title: "Shadows", track: .plain, unit: .percent)),
        .slider(.init(parameter: .whites, title: "Whites", track: .plain, unit: .percent)),
        .slider(.init(parameter: .blacks, title: "Blacks", track: .plain, unit: .percent)),
      ]
    )
    #expect(
      Section.color.items == [
        .grayPoint,
        .slider(.init(parameter: .warmth, title: "Temp", track: .temperature, unit: .percent)),
        .slider(.init(parameter: .tint, title: "Tint", track: .tint, unit: .percent)),
        .slider(.init(parameter: .vibrance, title: "Vibrance", track: .plain, unit: .percent)),
        .slider(.init(parameter: .saturation, title: "Saturation", track: .plain, unit: .percent)),
        .colorGrading,
      ]
    )
    #expect(
      Section.effects.items == [
        .slider(.init(parameter: .texture, title: "Texture", track: .plain, unit: .percent)),
        .slider(.init(parameter: .clarity, title: "Clarity", track: .plain, unit: .percent)),
        .slider(.init(parameter: .dehaze, title: "Dehaze", track: .plain, unit: .percent)),
        .slider(.init(parameter: .vignette, title: "Vignette", track: .plain, unit: .percent)),
        .grain,
      ]
    )
    #expect(Section.whiteBalanceTitle == "White Balance")
    #expect(Section.colorGradingTitle == "Color Grading")
    #expect(Self.rows.allSatisfy { $0.row.id == $0.row.parameter })
  }

  /// Lightroom has neither, so the library keeps the effects while no
  /// control edits them, and Reset removes them.
  @Test func `Brightness and Blur have no control, and Reset removes them`() {
    let titles = Section.allCases.flatMap(Self.titles(of:))
    #expect(titles.contains("Brightness") == false)
    #expect(titles.contains("Blur") == false)
    #expect(titles.contains("Radius") == false)

    for section in Section.allCases {
      let members = section.members(of: Self.full)
      #expect(members.effects.brightness == nil, "\(section)")
      #expect(members.effects.gaussianBlur == nil, "\(section)")
    }
    for parameter in Adjustment.allCases {
      var feature = Self.full
      Change.slider(parameter, 40).apply(to: &feature)
      #expect(feature.effects.brightness == Self.full.effects.brightness, "\(parameter)")
      #expect(feature.effects.gaussianBlur == Self.full.effects.gaussianBlur, "\(parameter)")
    }

    let cleared = Section.clearingAll(in: Self.full)
    #expect(cleared.effects.brightness == nil)
    #expect(cleared.effects.gaussianBlur == nil)
  }

  /// Highlights only recovers, and Vignette only strengthens, so their
  /// sliders start at their neutral value; the other rows are bipolar.
  @Test func `Each row's slider spans its range, and an absent member reads as zero`() {
    #expect(
      Self.rows.map { $0.row.parameter.sliderRange } == [
        -100...100,  // Exposure
        -100...100,  // Contrast
        0...100,  // Highlights
        -100...100,  // Shadows
        -100...100,  // Whites
        -100...100,  // Blacks
        -100...100,  // Temp
        -100...100,  // Tint
        -100...100,  // Vibrance
        -100...100,  // Saturation
        -100...100,  // Texture
        -100...100,  // Clarity
        -100...100,  // Dehaze
        0...100,  // Vignette
      ]
    )
    for (_, row) in Self.rows {
      #expect(row.parameter.sliderValue(in: Self.plain) == 0, "\(row.title)")
    }
  }

  /// A row writes into its own section's members only, and its card, which
  /// reads the section's members, shows the value it wrote.
  @Test func `Every row round-trips at its bounds, its midpoint and halfway to each bound`() throws {
    for (section, row) in Self.rows {
      let range = try #require(row.parameter.sliderRange)
      var base = Self.full
      section.clear(in: &base)

      for value in Self.values(in: range) {
        var feature = base
        Change.slider(row.parameter, value).apply(to: &feature)

        #expect(row.parameter.sliderValue(in: feature) == value, "\(row.title) at \(value)")
        #expect(row.parameter.sliderValue(in: section.members(of: feature)) == value, "\(row.title) at \(value)")
        #expect(section.hasValues(in: feature) == (value != 0), "\(row.title) at \(value)")

        var cleared = feature
        section.clear(in: &cleared)
        #expect(cleared == base, "\(row.title) at \(value) writes outside its section.")
      }
    }
  }

  @Test func `The grading axes are Blending and Balance`() {
    let axes = Section.gradingAxes

    #expect(axes.map(\.id) == ["blending", "balance"])
    #expect(axes.map(\.title) == ["Blending", "Balance"])
    #expect(axes.map(\.keyPath) == [\ColorGradingFeature.blending, \ColorGradingFeature.balance])
    #expect(axes.map(\.range) == [0...100, -100...100])
    #expect(axes.map(\.neutralValue) == [50, 0])
    #expect(axes.map(\.unit) == [.percent, .number])
    #expect(axes.map(\.track) == [.plain, .plain])
  }

  @Test func `The grain axes are Grain, Size and Roughness`() {
    let axes = Section.grainAxes

    #expect(axes.map(\.id) == ["amount", "size", "roughness"])
    #expect(axes.map(\.title) == ["Grain", "Size", "Roughness"])
    #expect(
      axes.map(\.keyPath) == [
        \GrainFeature.CameraRaw.amount,
        \GrainFeature.CameraRaw.size,
        \GrainFeature.CameraRaw.roughness,
      ]
    )
    #expect(axes.map(\.range) == [0...100, 0...100, 0...100])
    #expect(axes.map(\.neutralValue) == [0, 25, 50])
    #expect(axes.map(\.unit) == [.number, .number, .number])
    #expect(axes.map(\.track) == [.plain, .plain, .plain])
  }

  /// A card reads an absent grading as a neutral one, so every value reads
  /// back, including the neutral value that removes the member.
  @Test func `Every grading axis round-trips through a grading change`() {
    for axis in Section.gradingAxes {
      for value in Self.values(in: axis.range) + [axis.neutralValue] {
        var grading = ColorGradingFeature()
        grading[keyPath: axis.keyPath] = value
        var feature = Self.plain
        Change.colorGrading(grading).apply(to: &feature)

        let shown = feature.effects.colorGrading ?? ColorGradingFeature()
        #expect(shown[keyPath: axis.keyPath] == value, "\(axis.title) at \(value)")
        #expect((feature.effects.colorGrading == nil) == (value == axis.neutralValue), "\(axis.title) at \(value)")
      }
    }
  }

  /// A card reads absent grain as neutral grain, so every value reads back,
  /// including the neutral value that removes the member.
  @Test func `Every grain axis round-trips through a grain change`() {
    for axis in Section.grainAxes {
      for value in Self.values(in: axis.range) + [axis.neutralValue] {
        var grain = GrainFeature.CameraRaw(amount: 0)
        grain[keyPath: axis.keyPath] = value
        var feature = Self.plain
        Change.grain(grain).apply(to: &feature)

        let shown = feature.effects.grain ?? GrainFeature.CameraRaw(amount: 0)
        #expect(shown[keyPath: axis.keyPath] == value, "\(axis.title) at \(value)")
        #expect((feature.effects.grain == nil) == (value == axis.neutralValue), "\(axis.title) at \(value)")
      }
    }
  }

  @Test func `Every parameter belongs to the one section whose card shows it`() {
    for parameter in Adjustment.allCases {
      let section = Section.section(containing: parameter)
      let shown = section.items.contains { item in
        switch item {
        case .grayPoint:
          false
        case .slider(let row):
          row.parameter == parameter
        case .colorGrading:
          parameter == .colorGrading
        case .grain:
          parameter == .grain
        }
      }
      #expect(shown, "\(parameter) has no control in \(section).")
    }

    for (section, row) in Self.rows {
      #expect(Section.section(containing: row.parameter) == section, "\(row.title)")
    }
    let parameters = Self.rows.map { $0.row.parameter }
    #expect(Set(parameters).count == parameters.count, "A parameter has two rows.")
  }

  // MARK: - Members

  /// The drift rule: when Brightroom adds a member to the feature, this fails
  /// until the member has a section (an `Adjustment`, an item in the
  /// section's `items` and a line in its `copyMembers(from:to:)`) or joins the
  /// list of members no section owns.
  @Test func `Every member of the feature belongs to a section or to the list of members no section owns`() {
    // `full` sets every member, so a member Brightroom adds fails here until
    // `full` sets it too; then a section has to own it, or a list has to
    // name it.
    let unsetEffects = Self.members(of: Self.full.effects).subtracting(Self.setMembers(of: Self.full.effects))
    #expect(unsetEffects.isEmpty, "Set these effects in `full`: \(unsetEffects.sorted())")
    let unsetMembers = Self.members(of: Self.full)
      .subtracting(Self.setMembers(of: Self.full))
      .subtracting(["effects", "crop"])
    #expect(unsetMembers.isEmpty, "Set these members in `full`: \(unsetMembers.sorted())")

    // A section's members hold its own members over the crop, and nothing
    // else, so what they set is what the section owns.
    let sectionMembers = Section.allCases.map { $0.members(of: Self.full) }

    let effects = Self.members(of: Self.full.effects)
    let ownedEffects = Set(sectionMembers.flatMap { Self.setMembers(of: $0.effects) })
    let unownedEffects = effects.subtracting(ownedEffects).subtracting(Self.effectsNoSectionOwns)
    #expect(unownedEffects.isEmpty, "Give these effects a section, or list them as owned by none: \(unownedEffects.sorted())")
    #expect(ownedEffects.isDisjoint(with: Self.effectsNoSectionOwns), "A section owns a listed effect: \(ownedEffects.intersection(Self.effectsNoSectionOwns).sorted())")
    #expect(Self.effectsNoSectionOwns.isSubset(of: effects), "Not effects any more: \(Self.effectsNoSectionOwns.subtracting(effects).sorted())")

    let members = Self.members(of: Self.full).subtracting(["effects"])
    let ownedMembers = Set(sectionMembers.flatMap { Self.setMembers(of: $0) })
    let unownedMembers = members.subtracting(ownedMembers).subtracting(Self.featureMembersNoSectionOwns)
    #expect(unownedMembers.isEmpty, "Give these members a section, or list them as owned by none: \(unownedMembers.sorted())")
    #expect(ownedMembers.isDisjoint(with: Self.featureMembersNoSectionOwns), "A section owns a listed member: \(ownedMembers.intersection(Self.featureMembersNoSectionOwns).sorted())")
    #expect(Self.featureMembersNoSectionOwns.isSubset(of: members), "Not members any more: \(Self.featureMembersNoSectionOwns.subtracting(members).sorted())")
  }

  @Test func `A section has values when any of its members is set`() {
    for section in Section.allCases {
      #expect(section.hasValues(in: Self.full), "\(section)")
      #expect(section.hasValues(in: Self.plain) == false, "\(section)")
    }

    var feature = Self.plain
    feature.effects.clarity = ClarityFeature(amount: 10)
    #expect(Section.effects.hasValues(in: feature))
    #expect(Section.light.hasValues(in: feature) == false)

    var grain = Self.plain
    grain.effects.grain = GrainFeature.CameraRaw(amount: 0, size: 60)
    #expect(Section.effects.hasValues(in: grain), "Grain at zero amount keeps its shape.")

    var vibrance = Self.plain
    vibrance.effects.vibrance = VibranceFeature(amount: 10)
    #expect(Section.color.hasValues(in: vibrance))
  }

  @Test func `Clearing a section removes exactly its members`() {
    for section in Section.allCases {
      var cleared = Self.full
      section.clear(in: &cleared)

      #expect(cleared == Self.removingMembers(of: section, from: Self.full), "\(section)")
      #expect(section.hasValues(in: cleared) == false, "\(section)")
    }
  }

  @Test func `Copying a section's members back restores what clearing removed`() {
    let empty = ImageEditorFeature(crop: Self.full.crop)

    for section in Section.allCases {
      var feature = Self.full
      section.clear(in: &feature)
      section.copyMembers(from: Self.full, to: &feature)
      #expect(feature == Self.full, "\(section)")

      // Into a feature without values, only the section's members arrive.
      var target = empty
      section.copyMembers(from: Self.full, to: &target)
      #expect(Self.removingMembers(of: section, from: target) == empty, "\(section)")
      #expect(section.members(of: target) == section.members(of: Self.full), "\(section)")
    }
  }

  @Test func `A section's members hold its members and the crop, and nothing else`() {
    for section in Section.allCases {
      let members = section.members(of: Self.full)

      #expect(members.crop == Self.full.crop, "\(section)")
      #expect(Self.removingMembers(of: section, from: members) == ImageEditorFeature(crop: Self.full.crop), "\(section)")
      var restored = Self.removingMembers(of: section, from: Self.full)
      section.copyMembers(from: members, to: &restored)
      #expect(restored == Self.full, "\(section)")
      for other in Section.allCases where other != section {
        #expect(other.hasValues(in: members) == false, "\(section) holds \(other)")
      }
    }
  }

  /// Cards compare their section's members, so a change made by one card's
  /// control leaves every other card's input equal.
  @Test func `A change leaves the members of every other section equal`() {
    let changes: [Change] =
      Self.rows.map { Change.slider($0.row.parameter, 40) } + [
        .colorGrading(ColorGradingFeature(shadows: .init(hue: 30, saturation: 20))),
        .grain(GrainFeature.CameraRaw(amount: 50)),
        .whiteBalance(nil),
      ]

    for change in changes {
      var feature = Self.full
      change.apply(to: &feature)

      #expect(change.section.members(of: feature) != change.section.members(of: Self.full), "\(change)")
      for other in Section.allCases where other != change.section {
        #expect(other.members(of: feature) == other.members(of: Self.full), "\(change) changes \(other)")
      }
    }
  }

  /// The inspector's Reset keeps what no section shows, but brightness and
  /// the blur: the preset, sharpen, unsharp mask and fade, the custom
  /// effects, the painted blur and the crop.
  @Test func `Clearing every section keeps the members no section owns, but brightness and the blur`() {
    let full = Self.full
    let cleared = Section.clearingAll(in: full)

    // The sections alone leave brightness and the blur; Reset removes them.
    var sectionsCleared = full
    for section in Section.allCases {
      section.clear(in: &sectionsCleared)
    }
    #expect(sectionsCleared.effects.brightness == full.effects.brightness)
    #expect(sectionsCleared.effects.gaussianBlur == full.effects.gaussianBlur)

    #expect(
      cleared.effects
        == ImageEditorFeature.Effects(
          preset: full.effects.preset,
          sharpen: full.effects.sharpen,
          unsharpMask: full.effects.unsharpMask,
          fade: full.effects.fade,
          custom: full.effects.custom
        )
    )
    #expect(cleared.localBlur == full.localBlur)
    #expect(cleared.crop == full.crop)
    #expect(cleared.vignette == nil)
    #expect(Section.allCases.allSatisfy { $0.hasValues(in: cleared) == false })
    #expect(Section.clearingAll(in: Self.plain) == Self.plain)
  }

  // MARK: - Over an edit

  /// On a bitmap an edit is its feature: the functions over an edit give what
  /// those over its feature give.
  @Test func `A bitmap's edit has the members of its feature`() {
    let full = PhotoEdit(feature: Self.full)
    let plain = PhotoEdit(feature: Self.plain)
    for section in Section.allCases {
      #expect(section.hasValues(in: full) == section.hasValues(in: Self.full), "\(section)")
      #expect(section.hasValues(in: plain) == false, "\(section)")
      #expect(section.members(of: full) == PhotoEdit(feature: section.members(of: Self.full)), "\(section)")
      var cleared = full
      section.clear(in: &cleared)
      #expect(cleared == PhotoEdit(feature: Self.removingMembers(of: section, from: Self.full)), "\(section)")
    }
    #expect(Section.clearingAll(in: full) == PhotoEdit(feature: Section.clearingAll(in: Self.full)))
  }

  /// Light owns the development's exposure, which the Exposure row edits on a
  /// RAW photo, and keeps its white balance, which no section owns.
  @Test func `On a RAW photo, Light owns the development's exposure and no section its white balance`() {
    let balance = RAWDevelopment.WhiteBalance.temperatureTint(kelvin: 5200, tint: 10)
    let exposed = PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(whiteBalance: balance, exposureEV: 0.9))

    #expect(Section.light.hasValues(in: exposed))
    #expect(Section.color.hasValues(in: exposed) == false)
    #expect(Section.effects.hasValues(in: exposed) == false)
    #expect(Section.light.members(of: exposed) == PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(exposureEV: 0.9)))

    var cleared = exposed
    Section.light.clear(in: &cleared)
    #expect(cleared == PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(whiteBalance: balance)), "The white balance stays.")
    #expect(Section.light.hasValues(in: cleared) == false)

    var restored = cleared
    Section.light.copyMembers(from: Section.light.members(of: exposed), to: &restored)
    #expect(restored == exposed)

    // Color and Effects leave the development as it is.
    var others = exposed
    Section.color.clear(in: &others)
    Section.effects.clear(in: &others)
    #expect(others == exposed)

    // A white balance alone is no section's value, but Reset returns it.
    let balanced = PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(whiteBalance: balance))
    #expect(Section.allCases.allSatisfy { $0.hasValues(in: balanced) == false })
    #expect(Section.clearingAll(in: balanced) == PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment()))
  }

  @Test func `Clearing every section returns a RAW photo's development to the shooting settings`() {
    let edit = PhotoEdit(
      feature: Self.full,
      rawDevelopment: RAWDevelopment(whiteBalance: .temperatureTint(kelvin: 4800, tint: -12), exposureEV: -1.2)
    )
    let cleared = Section.clearingAll(in: edit)

    #expect(cleared.feature == Section.clearingAll(in: Self.full))
    #expect(cleared.rawDevelopment == RAWDevelopment())
    #expect(Section.allCases.allSatisfy { $0.hasValues(in: cleared) == false })
  }

  /// The editor never writes `effects.exposure` on a RAW photo, but one a
  /// document brings is a Light member: the switch, Reset Section and Reset
  /// remove it with the development's exposure.
  @Test func `A RAW photo's exposure effect is a Light member beside the development's exposure`() {
    var feature = Self.plain
    feature.effects.exposure = ExposureFeature(ev: 0.4)
    let edit = PhotoEdit(feature: feature, rawDevelopment: RAWDevelopment(exposureEV: 0.9))

    #expect(Adjustment.exposure.sliderValue(in: edit) == 50, "The row shows the development's exposure.")
    #expect(Section.light.members(of: edit) == edit)
    var cleared = edit
    Section.light.clear(in: &cleared)
    #expect(cleared == PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment()))
  }

  // MARK: - Switches

  @Test func `A section has a switch only while it has values or kept ones`() {
    let full = PhotoEdit(feature: Self.full)
    var switches = Section.Switches()
    #expect(switches.isEmpty)
    #expect(switches.state(of: .light, in: PhotoEdit(feature: Self.plain)) == nil)
    #expect(switches.state(of: .light, in: full) == .on)

    // Switching Light off: its members are kept, then removed.
    switches.keep(.light, from: full)
    var off = full
    Section.light.clear(in: &off)

    #expect(switches.isEmpty == false)
    #expect(switches.keptEdit(for: .light) == Section.light.members(of: full))
    #expect(switches.keptEdit(for: .color) == nil)
    #expect(switches.state(of: .light, in: off) == .off)
    #expect(switches.state(of: .color, in: off) == .on)
    #expect(switches.state(of: .light, in: full) == .on, "Values in the edit come before kept ones.")
  }

  @Test func `Keeping a section without values keeps nothing`() {
    let plain = PhotoEdit(feature: Self.plain)
    var switches = Section.Switches()
    switches.keep(.color, from: plain)

    #expect(switches.isEmpty)
    #expect(switches == Section.Switches())
    #expect(switches.state(of: .color, in: plain) == nil)
  }

  @Test func `A switched-off section shows its kept values`() {
    let full = PhotoEdit(feature: Self.full)
    var switches = Section.Switches()
    switches.keep(.light, from: full)
    var off = full
    Section.light.clear(in: &off)

    #expect(switches.shownEdit(for: .light, in: off) == full)
    #expect(switches.shownEdit(for: .color, in: off) == off)

    // Once the edit has values in the section again, they are shown.
    var edited = off
    Change.slider(.exposure, 20).apply(to: &edited)
    #expect(switches.shownEdit(for: .light, in: edited) == edited)
  }

  @Test func `Forgetting a section removes its switch once it has no values`() {
    let full = PhotoEdit(feature: Self.full)
    var switches = Section.Switches()
    switches.keep(.light, from: full)
    switches.keep(.effects, from: full)
    let off = Section.clearingAll(in: full)

    switches.forget(.light)
    #expect(switches.state(of: .light, in: off) == nil)
    #expect(switches.shownEdit(for: .light, in: off) == off)
    #expect(switches.state(of: .effects, in: off) == .off)

    switches.forgetAll()
    #expect(switches.isEmpty)
    #expect(switches.state(of: .effects, in: off) == nil)
  }

  /// The window's undo of a switch-off brings the section's members back: the
  /// section is on again, and its kept values are forgotten.
  @Test func `Following an edit forgets the sections it has values in`() {
    let full = PhotoEdit(feature: Self.full)
    var switches = Section.Switches()
    switches.keep(.light, from: full)
    switches.keep(.effects, from: full)
    var off = full
    Section.light.clear(in: &off)
    Section.effects.clear(in: &off)

    let kept = switches
    switches.follow(off)
    #expect(switches == kept, "Nothing came back.")

    var undone = off
    Section.light.copyMembers(from: full, to: &undone)
    switches.follow(undone)
    #expect(switches.keptEdit(for: .light) == nil)
    #expect(switches.keptEdit(for: .effects) == Section.effects.members(of: full))
    #expect(switches.state(of: .light, in: undone) == .on)
    #expect(switches.state(of: .effects, in: undone) == .off)
  }

  /// On a RAW photo the Light switch keeps and restores the development's
  /// exposure with the card's other values.
  @Test func `Switching Light off and on keeps a RAW photo's development exposure`() throws {
    var feature = Self.plain
    feature.effects.contrast = ContrastFeature(value: 0.1)
    let edit = PhotoEdit(feature: feature, rawDevelopment: RAWDevelopment(exposureEV: -0.9))
    var switches = Section.Switches()

    switches.keep(.light, from: edit)
    var off = edit
    Section.light.clear(in: &off)
    #expect(off == PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment()))
    #expect(switches.state(of: .light, in: off) == .off)
    #expect(switches.shownEdit(for: .light, in: off) == edit, "The dimmed row shows the kept exposure.")
    #expect(Adjustment.exposure.sliderValue(in: switches.shownEdit(for: .light, in: off)) == -50)

    var on = off
    Section.light.copyMembers(from: try #require(switches.keptEdit(for: .light)), to: &on)
    #expect(on == edit)

    // The window's undo of the switch-off brings the development's exposure
    // back alone: Light has values again, and its kept values go.
    switches.follow(PhotoEdit(feature: Self.plain, rawDevelopment: RAWDevelopment(exposureEV: -0.9)))
    #expect(switches.keptEdit(for: .light) == nil)
  }

  // MARK: - Changes

  @Test func `A slider change applies the parameter's slider value`() {
    for parameter in Adjustment.allCases {
      var changed = Self.full
      var expected = Self.full
      Change.slider(parameter, 37).apply(to: &changed)
      parameter.apply(sliderValue: 37, to: &expected)

      #expect(changed == expected, "\(parameter)")
    }
  }

  /// A hue at zero saturation is kept, so returning to the wheel keeps it.
  @Test func `A grading change removes the member only when the grading is neutral`() {
    var feature = Self.plain

    Change.colorGrading(ColorGradingFeature(global: .init(hue: 52))).apply(to: &feature)
    #expect(feature.effects.colorGrading == ColorGradingFeature(global: .init(hue: 52)))

    Change.colorGrading(ColorGradingFeature(blending: 30)).apply(to: &feature)
    #expect(feature.effects.colorGrading == ColorGradingFeature(blending: 30))

    Change.colorGrading(ColorGradingFeature()).apply(to: &feature)
    #expect(feature.effects.colorGrading == nil)
    #expect(feature == Self.plain)
  }

  /// Zero amount keeps an authored size, roughness and seed, so the next edit
  /// restores them.
  @Test func `A grain change removes the member only when the grain is neutral`() {
    var feature = Self.plain

    Change.grain(GrainFeature.CameraRaw(amount: 0, size: 42, roughness: 70, seed: 9)).apply(to: &feature)
    #expect(feature.effects.grain == GrainFeature.CameraRaw(amount: 0, size: 42, roughness: 70, seed: 9))

    Change.grain(GrainFeature.CameraRaw(amount: 0, seed: 9)).apply(to: &feature)
    #expect(feature.effects.grain == GrainFeature.CameraRaw(amount: 0, seed: 9))

    Change.grain(GrainFeature.CameraRaw(amount: 0)).apply(to: &feature)
    #expect(feature.effects.grain == nil)
    #expect(feature == Self.plain)
  }

  @Test func `A white balance change sets the member, and nil removes it`() {
    var feature = Self.full

    Change.whiteBalance(WhiteBalanceFeature(temperature: 1200, tint: 25)).apply(to: &feature)
    #expect(feature.effects.whiteBalance == WhiteBalanceFeature(temperature: 1200, tint: 25))

    Change.whiteBalance(nil).apply(to: &feature)
    var removed = Self.full
    removed.effects.whiteBalance = nil
    #expect(feature == removed, "The other members of the Color card stay.")
  }

  @Test func `Each change names its control's key and its section`() {
    for parameter in Adjustment.allCases {
      #expect(Change.slider(parameter, 10).key == .slider(parameter))
      #expect(Change.slider(parameter, 10).section == Section.section(containing: parameter))
    }
    #expect(Change.slider(.exposure, 10).key == Change.slider(.exposure, -40).key, "A slider's values are one operation.")
    #expect(Change.slider(.exposure, 10).key != Change.slider(.contrast, 10).key)

    #expect(Change.colorGrading(ColorGradingFeature()).key == .colorGrading)
    #expect(Change.colorGrading(ColorGradingFeature(balance: 20)).key == .colorGrading)
    #expect(Change.colorGrading(ColorGradingFeature()).section == .color)

    #expect(Change.grain(GrainFeature.CameraRaw(amount: 10)).key == .grain)
    #expect(Change.grain(GrainFeature.CameraRaw(amount: 10, size: 60)).key == .grain)
    #expect(Change.grain(GrainFeature.CameraRaw(amount: 10)).section == .effects)

    // Temp, Tint and the gray point all edit white balance, each as an
    // operation of its own.
    #expect(Change.whiteBalance(nil).key == .whiteBalance)
    #expect(Change.whiteBalance(nil).section == .color)
    #expect(Set([Change.slider(.warmth, 10).key, Change.slider(.tint, 10).key, Change.whiteBalance(nil).key]).count == 3)
  }
}
