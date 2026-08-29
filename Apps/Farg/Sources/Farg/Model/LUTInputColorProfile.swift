//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// Describes how one clip is interpreted before a creative LUT is evaluated.
///
/// A profile is source metadata authored by the user, so it belongs to the
/// individual `VideoClip` rather than the shared Look controls. Every analytic
/// case names both its transfer function and source gamut; a Log name alone is
/// not a complete color-space contract.
nonisolated enum LUTInputColorProfile: String, CaseIterable, Hashable, Sendable,
  Identifiable
{

  /// Preserves Färg's existing color-managed source path without an analytic
  /// camera-Log transform.
  case asRecorded

  // MARK: Apple

  /// Apple Log Profile v1: Apple Log transfer with BT.2020 primaries.
  case appleLog

  /// Apple Log Profile v2: Apple Log transfer with Apple Wide Gamut primaries.
  case appleLog2

  // MARK: ARRI

  /// ARRI LogC3 / Wide Gamut 3 using the EI-specific exposure-value curve.
  case arriLogC3EI160
  case arriLogC3EI200
  case arriLogC3EI250
  case arriLogC3EI320
  case arriLogC3EI400
  case arriLogC3EI500
  case arriLogC3EI640
  case arriLogC3EI800
  case arriLogC3EI1000
  case arriLogC3EI1280
  case arriLogC3EI1600

  /// ARRI LogC4 with ARRI Wide Gamut 4 primaries.
  case arriLogC4

  // MARK: Blackmagic Design

  /// Blackmagic Film Gen 5 with Blackmagic Wide Gamut Gen 4/5 primaries.
  case blackmagicFilmGen5

  // MARK: Canon

  /// Canon Log paired with the gamut explicitly recorded by the camera.
  case canonLogBT709
  case canonLogCinemaGamut

  /// Canon Log 2 paired with one of Canon's D65 recording gamuts.
  case canonLog2BT709
  case canonLog2BT2020
  case canonLog2CinemaGamut

  /// Canon Log 3 paired with one of Canon's D65 recording gamuts.
  case canonLog3BT709
  case canonLog3BT2020
  case canonLog3CinemaGamut

  // MARK: DJI

  /// DJI's published Zenmuse X9 D-Log / D-Gamut recording contract.
  ///
  /// This does not claim compatibility with D-Log M, D-Log 2, D-Cinelike, or
  /// unrelated DJI products that only publish camera-specific display LUTs.
  case djiDLogZenmuseX9

  // MARK: Fujifilm

  /// Fujifilm F-Log with F-Gamut, whose primaries equal BT.2020.
  case fujifilmFLog

  /// Fujifilm F-Log2 with the original F-Gamut primaries.
  case fujifilmFLog2

  /// Fujifilm F-Log2 transfer with F-Gamut C primaries.
  case fujifilmFLog2C

  // MARK: GoPro

  /// GoPro GP-Log2 as published for Mission 1, using BT.2020 primaries.
  case goProGPLog2

  // MARK: Insta360

  /// Insta360's published 10-bit I-Log transfer function in BT.2020.
  ///
  /// This does not claim compatibility with earlier I-Log implementations for
  /// which Insta360 has not published the same numeric contract.
  case insta360ILog10Bit

  // MARK: Leica

  /// Leica L-Log using the modern BT.2020 primaries defined by Leica.
  ///
  /// The legacy Leica SL (Typ 601) BT.709 variant is intentionally not covered.
  case leicaLLogRec2020

  // MARK: Nikon

  /// Nikon's 10-bit N-Log transfer paired with BT.2020 primaries.
  case nikonNLog

  // MARK: Panasonic

  /// Panasonic V-Log or V-Log L paired with V-Gamut.
  ///
  /// Panasonic defines V-Log L with the same transfer and gamut; its reduced
  /// capture range changes the clipping point, not this inverse transform.
  case panasonicVLog

  // MARK: RED

  /// RED IPP2 Log3G10 paired with REDWideGamutRGB.
  case redLog3G10

  // MARK: Sony

  /// Sony S-Log3 paired with one of its two specified in-camera gamuts.
  case sonySLog3SGamut3
  case sonySLog3SGamut3Cine

  var id: Self { self }

  /// Manufacturer group used to keep the long source-profile menu scannable.
  nonisolated enum Manufacturer: String, CaseIterable, Identifiable, Sendable {
    case apple
    case arri
    case blackmagicDesign
    case canon
    case dji
    case fujifilm
    case goPro
    case insta360
    case leica
    case nikon
    case panasonic
    case red
    case sony

    var id: Self { self }

    /// Localized section title shown in the LUT Input picker.
    var title: LocalizedStringResource {
      switch self {
      case .apple: "Apple"
      case .arri: "ARRI"
      case .blackmagicDesign: "Blackmagic Design"
      case .canon: "Canon"
      case .dji: "DJI"
      case .fujifilm: "Fujifilm"
      case .goPro: "GoPro"
      case .insta360: "Insta360"
      case .leica: "Leica"
      case .nikon: "Nikon"
      case .panasonic: "Panasonic"
      case .red: "RED"
      case .sony: "Sony"
      }
    }

    /// Profiles belonging to this manufacturer in stable UI order.
    var profiles: [LUTInputColorProfile] {
      LUTInputColorProfile.allCases.filter { $0.manufacturer == self }
    }
  }

  /// Manufacturer that owns this analytic recording profile.
  var manufacturer: Manufacturer? {
    switch self {
    case .asRecorded:
      nil
    case .appleLog, .appleLog2:
      .apple
    case .arriLogC3EI160, .arriLogC3EI200, .arriLogC3EI250,
      .arriLogC3EI320, .arriLogC3EI400, .arriLogC3EI500,
      .arriLogC3EI640, .arriLogC3EI800, .arriLogC3EI1000,
      .arriLogC3EI1280, .arriLogC3EI1600, .arriLogC4:
      .arri
    case .blackmagicFilmGen5:
      .blackmagicDesign
    case .canonLogBT709, .canonLogCinemaGamut, .canonLog2BT709,
      .canonLog2BT2020, .canonLog2CinemaGamut, .canonLog3BT709,
      .canonLog3BT2020, .canonLog3CinemaGamut:
      .canon
    case .djiDLogZenmuseX9:
      .dji
    case .fujifilmFLog, .fujifilmFLog2, .fujifilmFLog2C:
      .fujifilm
    case .goProGPLog2:
      .goPro
    case .insta360ILog10Bit:
      .insta360
    case .leicaLLogRec2020:
      .leica
    case .nikonNLog:
      .nikon
    case .panasonicVLog:
      .panasonic
    case .redLog3G10:
      .red
    case .sonySLog3SGamut3, .sonySLog3SGamut3Cine:
      .sony
    }
  }

  /// The explicit transfer-and-gamut name shown in the picker and inspector.
  var title: LocalizedStringResource {
    switch self {
    case .asRecorded: "As Recorded"
    case .appleLog: "Apple Log / BT.2020"
    case .appleLog2: "Apple Log 2 / Apple Wide Gamut"
    case .arriLogC3EI160: "ARRI LogC3 / AWG3 (EI 160)"
    case .arriLogC3EI200: "ARRI LogC3 / AWG3 (EI 200)"
    case .arriLogC3EI250: "ARRI LogC3 / AWG3 (EI 250)"
    case .arriLogC3EI320: "ARRI LogC3 / AWG3 (EI 320)"
    case .arriLogC3EI400: "ARRI LogC3 / AWG3 (EI 400)"
    case .arriLogC3EI500: "ARRI LogC3 / AWG3 (EI 500)"
    case .arriLogC3EI640: "ARRI LogC3 / AWG3 (EI 640)"
    case .arriLogC3EI800: "ARRI LogC3 / AWG3 (EI 800)"
    case .arriLogC3EI1000: "ARRI LogC3 / AWG3 (EI 1000)"
    case .arriLogC3EI1280: "ARRI LogC3 / AWG3 (EI 1280)"
    case .arriLogC3EI1600: "ARRI LogC3 / AWG3 (EI 1600)"
    case .arriLogC4: "ARRI LogC4 / AWG4"
    case .blackmagicFilmGen5:
      "Blackmagic Film Gen 5 / Wide Gamut"
    case .canonLogBT709: "Canon Log / BT.709"
    case .canonLogCinemaGamut: "Canon Log / Cinema Gamut"
    case .canonLog2BT709: "Canon Log 2 / BT.709"
    case .canonLog2BT2020: "Canon Log 2 / BT.2020"
    case .canonLog2CinemaGamut: "Canon Log 2 / Cinema Gamut"
    case .canonLog3BT709: "Canon Log 3 / BT.709"
    case .canonLog3BT2020: "Canon Log 3 / BT.2020"
    case .canonLog3CinemaGamut: "Canon Log 3 / Cinema Gamut"
    case .djiDLogZenmuseX9: "DJI D-Log / D-Gamut (Zenmuse X9)"
    case .fujifilmFLog: "Fujifilm F-Log / F-Gamut"
    case .fujifilmFLog2: "Fujifilm F-Log2 / F-Gamut"
    case .fujifilmFLog2C: "Fujifilm F-Log2 C / F-Gamut C"
    case .goProGPLog2: "GoPro GP-Log2 / BT.2020"
    case .insta360ILog10Bit: "Insta360 I-Log (10-bit) / BT.2020"
    case .leicaLLogRec2020: "Leica L-Log / BT.2020"
    case .nikonNLog: "Nikon N-Log / BT.2020"
    case .panasonicVLog: "Panasonic V-Log / V-Log L / V-Gamut"
    case .redLog3G10: "RED Log3G10 / REDWideGamutRGB"
    case .sonySLog3SGamut3: "Sony S-Log3 / S-Gamut3"
    case .sonySLog3SGamut3Cine: "Sony S-Log3 / S-Gamut3.Cine"
    }
  }

  /// Explains the transform owned by this choice without implying a display
  /// transform or automatic camera detection.
  var detail: LocalizedStringResource {
    switch self {
    case .asRecorded:
      "No input color transform"
    default:
      "DaVinci Wide Gamut / Intermediate before LUT"
    }
  }

  /// Whether an official analytic source transform is available for this case.
  var hasAnalyticTransform: Bool {
    cameraLogSpecification != nil
  }
}
