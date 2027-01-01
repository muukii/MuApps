//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

/// A stable, display-oriented description of a color transfer function.
///
/// Transfer functions describe how encoded component values relate to light.
/// This metadata type intentionally carries no equations or rendering behavior;
/// exact decoding remains owned by `CameraLogSpecification`.
package nonisolated struct ColorTransferFunctionDescriptor: Identifiable, Hashable,
  Sendable
{
  /// A stable key suitable for future persisted references.
  package let id: String

  /// The adopted standalone display name, including its manufacturer.
  package let name: String
}

extension ColorTransferFunctionDescriptor {

  /// Standard display-referred transfer functions.
  nonisolated enum Standard {
    static let gamma24 = ColorTransferFunctionDescriptor(
      id: "transfer.standard.gamma-2-4",
      name: "Gamma 2.4"
    )
  }

  /// Apple camera Log transfer functions.
  nonisolated enum Apple {
    static let appleLog = ColorTransferFunctionDescriptor(
      id: "transfer.apple.log",
      name: "Apple Log"
    )
    static let appleLog2 = ColorTransferFunctionDescriptor(
      id: "transfer.apple.log-2",
      name: "Apple Log 2"
    )
  }

  /// ARRI camera Log transfer functions.
  nonisolated enum ARRI {
    static let logC3 = ColorTransferFunctionDescriptor(
      id: "transfer.arri.log-c3",
      name: "ARRI LogC3"
    )
    static let logC4 = ColorTransferFunctionDescriptor(
      id: "transfer.arri.log-c4",
      name: "ARRI LogC4"
    )
  }

  /// Blackmagic Design camera Log transfer functions.
  nonisolated enum BlackmagicDesign {
    static let blackmagicFilm = ColorTransferFunctionDescriptor(
      id: "transfer.blackmagic-design.film",
      name: "Blackmagic Design Film"
    )

    /// Uses the catalog's compound label for Film gamma with Generation 5
    /// color science, which Blackmagic's current SDK models separately.
    static let blackmagicFilmGen5 = ColorTransferFunctionDescriptor(
      id: "transfer.blackmagic-design.film-gen-5",
      name: "Blackmagic Design Film Gen 5"
    )
  }

  /// Canon camera Log transfer functions.
  nonisolated enum Canon {
    static let canonLog = ColorTransferFunctionDescriptor(
      id: "transfer.canon.log",
      name: "Canon Log"
    )
    static let canonLog2 = ColorTransferFunctionDescriptor(
      id: "transfer.canon.log-2",
      name: "Canon Log 2"
    )
    static let canonLog3 = ColorTransferFunctionDescriptor(
      id: "transfer.canon.log-3",
      name: "Canon Log 3"
    )
  }

  /// DaVinci Resolve working-space transfer functions.
  nonisolated enum DaVinci {
    static let intermediate = ColorTransferFunctionDescriptor(
      id: "transfer.davinci.intermediate",
      name: "DaVinci Intermediate"
    )
  }

  /// DJI camera Log transfer functions.
  nonisolated enum DJI {
    static let dLog = ColorTransferFunctionDescriptor(
      id: "transfer.dji.d-log",
      name: "DJI D-Log"
    )
  }

  /// Fujifilm camera Log transfer functions.
  nonisolated enum Fujifilm {
    static let fLog = ColorTransferFunctionDescriptor(
      id: "transfer.fujifilm.f-log",
      name: "Fujifilm F-Log"
    )
    static let fLog2 = ColorTransferFunctionDescriptor(
      id: "transfer.fujifilm.f-log-2",
      name: "Fujifilm F-Log2"
    )

    /// Adopts Fujifilm's spaced spelling; its official material also uses
    /// the compact `F-Log2C` form for the same transfer function.
    static let fLog2C = ColorTransferFunctionDescriptor(
      id: "transfer.fujifilm.f-log-2-c",
      name: "Fujifilm F-Log2 C"
    )
  }

  /// GoPro camera Log transfer functions.
  nonisolated enum GoPro {
    static let gpLog2 = ColorTransferFunctionDescriptor(
      id: "transfer.gopro.gp-log-2",
      name: "GoPro GP-Log2"
    )
  }

  /// Insta360 camera Log transfer functions.
  nonisolated enum Insta360 {
    static let iLog = ColorTransferFunctionDescriptor(
      id: "transfer.insta360.i-log",
      name: "Insta360 I-Log"
    )
  }

  /// Leica camera Log transfer functions.
  nonisolated enum Leica {
    static let lLog = ColorTransferFunctionDescriptor(
      id: "transfer.leica.l-log",
      name: "Leica L-Log"
    )
  }

  /// Nikon camera Log transfer functions.
  nonisolated enum Nikon {
    static let nLog = ColorTransferFunctionDescriptor(
      id: "transfer.nikon.n-log",
      name: "Nikon N-Log"
    )
  }

  /// Panasonic camera Log transfer functions.
  nonisolated enum Panasonic {
    static let vLog = ColorTransferFunctionDescriptor(
      id: "transfer.panasonic.v-log",
      name: "Panasonic V-Log"
    )
  }

  /// RED camera Log transfer functions.
  nonisolated enum RED {
    static let log3G10 = ColorTransferFunctionDescriptor(
      id: "transfer.red.log3g10",
      name: "RED Log3G10"
    )
    static let redlogFilm = ColorTransferFunctionDescriptor(
      id: "transfer.red.redlogfilm",
      name: "REDlogFilm"
    )
  }

  /// Samsung camera Log transfer functions.
  nonisolated enum Samsung {
    static let samsungLog = ColorTransferFunctionDescriptor(
      id: "transfer.samsung.log",
      name: "Samsung Log"
    )
  }

  /// Sony camera Log transfer functions.
  nonisolated enum Sony {
    static let sLog = ColorTransferFunctionDescriptor(
      id: "transfer.sony.s-log",
      name: "Sony S-Log"
    )
    static let sLog2 = ColorTransferFunctionDescriptor(
      id: "transfer.sony.s-log-2",
      name: "Sony S-Log2"
    )
    static let sLog3 = ColorTransferFunctionDescriptor(
      id: "transfer.sony.s-log-3",
      name: "Sony S-Log3"
    )
  }

  /// Built-in transfer functions in the catalog's adopted display order.
  package nonisolated static let all: [Self] = [
    Standard.gamma24,
    Apple.appleLog,
    Apple.appleLog2,
    ARRI.logC3,
    ARRI.logC4,
    BlackmagicDesign.blackmagicFilm,
    BlackmagicDesign.blackmagicFilmGen5,
    Canon.canonLog,
    Canon.canonLog2,
    Canon.canonLog3,
    DJI.dLog,
    Fujifilm.fLog,
    Fujifilm.fLog2,
    Fujifilm.fLog2C,
    GoPro.gpLog2,
    Insta360.iLog,
    Leica.lLog,
    Nikon.nLog,
    Panasonic.vLog,
    RED.log3G10,
    RED.redlogFilm,
    Samsung.samsungLog,
    Sony.sLog,
    Sony.sLog2,
    Sony.sLog3,
    DaVinci.intermediate,
  ]
}

/// A stable, display-oriented description of an RGB color gamut.
///
/// The descriptor names a published set of primaries and its associated white
/// point. It does not duplicate the numeric matrices used by Farg's renderer.
package nonisolated struct ColorGamutDescriptor: Identifiable, Hashable, Sendable {
  /// A stable key suitable for future persisted references.
  package let id: String

  /// The adopted standalone display name for the gamut.
  package let name: String
}

extension ColorGamutDescriptor {

  /// Standardized RGB gamuts shared by multiple manufacturers.
  nonisolated enum Standard {
    static let bt709 = ColorGamutDescriptor(
      id: "gamut.standard.bt-709",
      name: "BT.709"
    )
    static let bt2020 = ColorGamutDescriptor(
      id: "gamut.standard.bt-2020",
      name: "BT.2020"
    )
  }

  /// Apple RGB gamuts.
  nonisolated enum Apple {
    static let wideGamut = ColorGamutDescriptor(
      id: "gamut.apple.wide-gamut",
      name: "Apple Wide Gamut"
    )
  }

  /// ARRI RGB gamuts.
  nonisolated enum ARRI {
    static let wideGamut3 = ColorGamutDescriptor(
      id: "gamut.arri.wide-gamut-3",
      name: "ARRI Wide Gamut 3"
    )
    static let wideGamut4 = ColorGamutDescriptor(
      id: "gamut.arri.wide-gamut-4",
      name: "ARRI Wide Gamut 4"
    )
  }

  /// Blackmagic Design camera RGB gamuts.
  nonisolated enum BlackmagicDesign {
    static let wideGamutGen45 = ColorGamutDescriptor(
      id: "gamut.blackmagic-design.wide-gamut-gen-4-5",
      name: "Blackmagic Wide Gamut Gen 4/5"
    )
  }

  /// Canon camera RGB gamuts.
  nonisolated enum Canon {
    static let cinemaGamut = ColorGamutDescriptor(
      id: "gamut.canon.cinema-gamut",
      name: "Canon Cinema Gamut"
    )
  }

  /// DaVinci Resolve working-space RGB gamuts.
  nonisolated enum DaVinci {
    static let wideGamut = ColorGamutDescriptor(
      id: "gamut.davinci.wide-gamut",
      name: "DaVinci Wide Gamut"
    )
  }

  /// DJI camera RGB gamuts.
  nonisolated enum DJI {
    static let dGamut = ColorGamutDescriptor(
      id: "gamut.dji.d-gamut",
      name: "DJI D-Gamut"
    )
  }

  /// Fujifilm camera RGB gamuts.
  nonisolated enum Fujifilm {
    static let fGamut = ColorGamutDescriptor(
      id: "gamut.fujifilm.f-gamut",
      name: "Fujifilm F-Gamut"
    )
    static let fGamutC = ColorGamutDescriptor(
      id: "gamut.fujifilm.f-gamut-c",
      name: "Fujifilm F-Gamut C"
    )
  }

  /// Panasonic camera RGB gamuts.
  nonisolated enum Panasonic {
    static let vGamut = ColorGamutDescriptor(
      id: "gamut.panasonic.v-gamut",
      name: "Panasonic V-Gamut"
    )
  }

  /// RED camera RGB gamuts.
  nonisolated enum RED {
    static let wideGamutRGB = ColorGamutDescriptor(
      id: "gamut.red.wide-gamut-rgb",
      name: "REDWideGamutRGB"
    )
  }

  /// Sony camera RGB gamuts.
  nonisolated enum Sony {
    static let sGamut3 = ColorGamutDescriptor(
      id: "gamut.sony.s-gamut-3",
      name: "Sony S-Gamut3"
    )
    static let sGamut3Cine = ColorGamutDescriptor(
      id: "gamut.sony.s-gamut-3-cine",
      name: "Sony S-Gamut3.Cine"
    )
  }

  /// Built-in gamuts in deterministic catalog order.
  package nonisolated static let all: [Self] = [
    Standard.bt709,
    Standard.bt2020,
    Apple.wideGamut,
    ARRI.wideGamut3,
    ARRI.wideGamut4,
    BlackmagicDesign.wideGamutGen45,
    Canon.cinemaGamut,
    DJI.dGamut,
    Fujifilm.fGamut,
    Fujifilm.fGamutC,
    Panasonic.vGamut,
    RED.wideGamutRGB,
    Sony.sGamut3,
    Sony.sGamut3Cine,
    DaVinci.wideGamut,
  ]
}

/// A complete named RGB color space composed from transfer and gamut metadata.
///
/// `name` remains explicit because adopted vendor terminology does not use one
/// universal component order. The descriptor carries identity only; render
/// coefficients are resolved separately by `CameraLogSpecification`.
package nonisolated struct ColorSpaceDescriptor: Identifiable, Hashable, Sendable {
  /// A vendor grouping used by catalogs and selection interfaces.
  package nonisolated enum Vendor: String, CaseIterable, Identifiable, Sendable {
    case standard
    case apple
    case arri
    case blackmagicDesign
    case canon
    case daVinci
    case dji
    case fujifilm
    case goPro
    case insta360
    case leica
    case nikon
    case panasonic
    case red
    case sony

    package var id: Self { self }

    /// The manufacturer or color-system name shown as a section title.
    package var name: String {
      switch self {
      case .standard: "Standard"
      case .apple: "Apple"
      case .arri: "ARRI"
      case .blackmagicDesign: "Blackmagic Design"
      case .canon: "Canon"
      case .daVinci: "DaVinci"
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

    /// Returns this vendor's members from a caller-provided catalog.
    ///
    /// The source catalog owns the order so every presentation can share the
    /// same vendor hierarchy without owning another ordering table.
    package nonisolated func colorSpaces(
      in catalog: [ColorSpaceDescriptor]
    ) -> [ColorSpaceDescriptor] {
      catalog.filter { $0.vendor == self }
    }

    /// Selectable LUT input spaces from this vendor in stable UI order.
    package nonisolated var lutInputColorSpaces: [ColorSpaceDescriptor] {
      colorSpaces(in: ColorSpaceDescriptor.lutInputOptions)
    }
  }

  /// A stable key suitable for future persisted LUT metadata.
  package let id: String

  /// The adopted complete display name for this transfer-and-gamut pairing.
  package let name: String

  /// The vendor or color system that owns this named color space.
  package let vendor: Vendor

  /// The function relating encoded RGB values to light.
  package let transferFunction: ColorTransferFunctionDescriptor

  /// The RGB primaries and white point used by the encoded values.
  package let gamut: ColorGamutDescriptor
}

extension ColorSpaceDescriptor {

  /// Standard display-referred RGB color spaces.
  package nonisolated enum Standard {
    /// Farg's current SDR LUT mastering and delivery contract.
    package static let rec709Gamma24 = ColorSpaceDescriptor(
      id: "color-space.standard.rec-709.gamma-2-4",
      name: "Rec.709 / Gamma 2.4",
      vendor: .standard,
      transferFunction: ColorTransferFunctionDescriptor.Standard.gamma24,
      gamut: ColorGamutDescriptor.Standard.bt709
    )
  }

  /// Apple camera recording color spaces.
  package nonisolated enum Apple {
    package static let appleLogBT2020 = ColorSpaceDescriptor(
      id: "color-space.apple.log.bt-2020",
      name: "Apple Log / BT.2020",
      vendor: .apple,
      transferFunction: ColorTransferFunctionDescriptor.Apple.appleLog,
      gamut: ColorGamutDescriptor.Standard.bt2020
    )
    package static let appleLog2WideGamut = ColorSpaceDescriptor(
      id: "color-space.apple.log-2.wide-gamut",
      name: "Apple Log 2 / Apple Wide Gamut",
      vendor: .apple,
      transferFunction: ColorTransferFunctionDescriptor.Apple.appleLog2,
      gamut: ColorGamutDescriptor.Apple.wideGamut
    )
  }

  /// ARRI camera recording color spaces.
  nonisolated enum ARRI {
    static let logC3EI160WideGamut3 = logC3(exposureIndex: 160)
    static let logC3EI200WideGamut3 = logC3(exposureIndex: 200)
    static let logC3EI250WideGamut3 = logC3(exposureIndex: 250)
    static let logC3EI320WideGamut3 = logC3(exposureIndex: 320)
    static let logC3EI400WideGamut3 = logC3(exposureIndex: 400)
    static let logC3EI500WideGamut3 = logC3(exposureIndex: 500)
    static let logC3EI640WideGamut3 = logC3(exposureIndex: 640)
    static let logC3EI800WideGamut3 = logC3(exposureIndex: 800)
    static let logC3EI1000WideGamut3 = logC3(exposureIndex: 1000)
    static let logC3EI1280WideGamut3 = logC3(exposureIndex: 1280)
    static let logC3EI1600WideGamut3 = logC3(exposureIndex: 1600)

    static let logC4WideGamut4 = ColorSpaceDescriptor(
      id: "color-space.arri.log-c4.wide-gamut-4",
      name: "ARRI LogC4 / AWG4",
      vendor: .arri,
      transferFunction: ColorTransferFunctionDescriptor.ARRI.logC4,
      gamut: ColorGamutDescriptor.ARRI.wideGamut4
    )

    private static func logC3(exposureIndex: Int) -> ColorSpaceDescriptor {
      ColorSpaceDescriptor(
        id: "color-space.arri.log-c3.wide-gamut-3.ei-\(exposureIndex)",
        name: "ARRI LogC3 / AWG3 (EI \(exposureIndex))",
        vendor: .arri,
        transferFunction: ColorTransferFunctionDescriptor.ARRI.logC3,
        gamut: ColorGamutDescriptor.ARRI.wideGamut3
      )
    }
  }

  /// Blackmagic Design camera recording color spaces.
  nonisolated enum BlackmagicDesign {
    static let filmGen5WideGamutGen45 = ColorSpaceDescriptor(
      id: "color-space.blackmagic-design.film-gen-5.wide-gamut",
      name: "Blackmagic Film Gen 5 / Wide Gamut",
      vendor: .blackmagicDesign,
      transferFunction:
        ColorTransferFunctionDescriptor.BlackmagicDesign.blackmagicFilmGen5,
      gamut: ColorGamutDescriptor.BlackmagicDesign.wideGamutGen45
    )
  }

  /// Canon camera recording color spaces.
  nonisolated enum Canon {
    static let canonLogBT709 = ColorSpaceDescriptor(
      id: "color-space.canon.log.bt-709",
      name: "Canon Log / BT.709",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog,
      gamut: ColorGamutDescriptor.Standard.bt709
    )
    static let canonLogCinemaGamut = ColorSpaceDescriptor(
      id: "color-space.canon.log.cinema-gamut",
      name: "Canon Log / Cinema Gamut",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog,
      gamut: ColorGamutDescriptor.Canon.cinemaGamut
    )
    static let canonLog2BT709 = ColorSpaceDescriptor(
      id: "color-space.canon.log-2.bt-709",
      name: "Canon Log 2 / BT.709",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog2,
      gamut: ColorGamutDescriptor.Standard.bt709
    )
    static let canonLog2BT2020 = ColorSpaceDescriptor(
      id: "color-space.canon.log-2.bt-2020",
      name: "Canon Log 2 / BT.2020",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog2,
      gamut: ColorGamutDescriptor.Standard.bt2020
    )
    static let canonLog2CinemaGamut = ColorSpaceDescriptor(
      id: "color-space.canon.log-2.cinema-gamut",
      name: "Canon Log 2 / Cinema Gamut",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog2,
      gamut: ColorGamutDescriptor.Canon.cinemaGamut
    )
    static let canonLog3BT709 = ColorSpaceDescriptor(
      id: "color-space.canon.log-3.bt-709",
      name: "Canon Log 3 / BT.709",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog3,
      gamut: ColorGamutDescriptor.Standard.bt709
    )
    static let canonLog3BT2020 = ColorSpaceDescriptor(
      id: "color-space.canon.log-3.bt-2020",
      name: "Canon Log 3 / BT.2020",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog3,
      gamut: ColorGamutDescriptor.Standard.bt2020
    )
    static let canonLog3CinemaGamut = ColorSpaceDescriptor(
      id: "color-space.canon.log-3.cinema-gamut",
      name: "Canon Log 3 / Cinema Gamut",
      vendor: .canon,
      transferFunction: ColorTransferFunctionDescriptor.Canon.canonLog3,
      gamut: ColorGamutDescriptor.Canon.cinemaGamut
    )
  }

  /// DaVinci Resolve working color spaces.
  nonisolated enum DaVinci {
    static let wideGamutIntermediate = ColorSpaceDescriptor(
      id: "color-space.davinci.wide-gamut.intermediate",
      name: "DaVinci Wide Gamut / Intermediate",
      vendor: .daVinci,
      transferFunction: ColorTransferFunctionDescriptor.DaVinci.intermediate,
      gamut: ColorGamutDescriptor.DaVinci.wideGamut
    )
  }

  /// DJI camera recording color spaces.
  nonisolated enum DJI {
    static let dLogDGamutZenmuseX9 = ColorSpaceDescriptor(
      id: "color-space.dji.d-log.d-gamut.zenmuse-x9",
      name: "DJI D-Log / D-Gamut (Zenmuse X9)",
      vendor: .dji,
      transferFunction: ColorTransferFunctionDescriptor.DJI.dLog,
      gamut: ColorGamutDescriptor.DJI.dGamut
    )
  }

  /// Fujifilm camera recording color spaces.
  nonisolated enum Fujifilm {
    static let fLogFGamut = ColorSpaceDescriptor(
      id: "color-space.fujifilm.f-log.f-gamut",
      name: "Fujifilm F-Log / F-Gamut",
      vendor: .fujifilm,
      transferFunction: ColorTransferFunctionDescriptor.Fujifilm.fLog,
      gamut: ColorGamutDescriptor.Fujifilm.fGamut
    )
    static let fLog2FGamut = ColorSpaceDescriptor(
      id: "color-space.fujifilm.f-log-2.f-gamut",
      name: "Fujifilm F-Log2 / F-Gamut",
      vendor: .fujifilm,
      transferFunction: ColorTransferFunctionDescriptor.Fujifilm.fLog2,
      gamut: ColorGamutDescriptor.Fujifilm.fGamut
    )
    static let fLog2CFGamutC = ColorSpaceDescriptor(
      id: "color-space.fujifilm.f-log-2-c.f-gamut-c",
      name: "Fujifilm F-Log2 C / F-Gamut C",
      vendor: .fujifilm,
      transferFunction: ColorTransferFunctionDescriptor.Fujifilm.fLog2C,
      gamut: ColorGamutDescriptor.Fujifilm.fGamutC
    )
  }

  /// GoPro camera recording color spaces.
  nonisolated enum GoPro {
    static let gpLog2BT2020 = ColorSpaceDescriptor(
      id: "color-space.gopro.gp-log-2.bt-2020",
      name: "GoPro GP-Log2 / BT.2020",
      vendor: .goPro,
      transferFunction: ColorTransferFunctionDescriptor.GoPro.gpLog2,
      gamut: ColorGamutDescriptor.Standard.bt2020
    )
  }

  /// Insta360 camera recording color spaces.
  nonisolated enum Insta360 {
    static let iLog10BitBT2020 = ColorSpaceDescriptor(
      id: "color-space.insta360.i-log-10-bit.bt-2020",
      name: "Insta360 I-Log (10-bit) / BT.2020",
      vendor: .insta360,
      transferFunction: ColorTransferFunctionDescriptor.Insta360.iLog,
      gamut: ColorGamutDescriptor.Standard.bt2020
    )
  }

  /// Leica camera recording color spaces.
  nonisolated enum Leica {
    static let lLogBT2020 = ColorSpaceDescriptor(
      id: "color-space.leica.l-log.bt-2020",
      name: "Leica L-Log / BT.2020",
      vendor: .leica,
      transferFunction: ColorTransferFunctionDescriptor.Leica.lLog,
      gamut: ColorGamutDescriptor.Standard.bt2020
    )
  }

  /// Nikon camera recording color spaces.
  nonisolated enum Nikon {
    static let nLogBT2020 = ColorSpaceDescriptor(
      id: "color-space.nikon.n-log.bt-2020",
      name: "Nikon N-Log / BT.2020",
      vendor: .nikon,
      transferFunction: ColorTransferFunctionDescriptor.Nikon.nLog,
      gamut: ColorGamutDescriptor.Standard.bt2020
    )
  }

  /// Panasonic camera recording color spaces.
  nonisolated enum Panasonic {
    static let vLogVGamut = ColorSpaceDescriptor(
      id: "color-space.panasonic.v-log.v-gamut",
      name: "Panasonic V-Log / V-Log L / V-Gamut",
      vendor: .panasonic,
      transferFunction: ColorTransferFunctionDescriptor.Panasonic.vLog,
      gamut: ColorGamutDescriptor.Panasonic.vGamut
    )
  }

  /// RED camera recording color spaces.
  nonisolated enum RED {
    static let log3G10WideGamutRGB = ColorSpaceDescriptor(
      id: "color-space.red.log3g10.wide-gamut-rgb",
      name: "RED Log3G10 / REDWideGamutRGB",
      vendor: .red,
      transferFunction: ColorTransferFunctionDescriptor.RED.log3G10,
      gamut: ColorGamutDescriptor.RED.wideGamutRGB
    )
  }

  /// Sony camera recording color spaces.
  nonisolated enum Sony {
    static let sLog3SGamut3 = ColorSpaceDescriptor(
      id: "color-space.sony.s-log-3.s-gamut-3",
      name: "Sony S-Log3 / S-Gamut3",
      vendor: .sony,
      transferFunction: ColorTransferFunctionDescriptor.Sony.sLog3,
      gamut: ColorGamutDescriptor.Sony.sGamut3
    )
    static let sLog3SGamut3Cine = ColorSpaceDescriptor(
      id: "color-space.sony.s-log-3.s-gamut-3-cine",
      name: "Sony S-Log3 / S-Gamut3.Cine",
      vendor: .sony,
      transferFunction: ColorTransferFunctionDescriptor.Sony.sLog3,
      gamut: ColorGamutDescriptor.Sony.sGamut3Cine
    )
  }

  /// Camera color spaces with a complete verified analytic LUT-input transform.
  package nonisolated static let lutInputOptions: [Self] = [
    Apple.appleLogBT2020,
    Apple.appleLog2WideGamut,
    ARRI.logC3EI160WideGamut3,
    ARRI.logC3EI200WideGamut3,
    ARRI.logC3EI250WideGamut3,
    ARRI.logC3EI320WideGamut3,
    ARRI.logC3EI400WideGamut3,
    ARRI.logC3EI500WideGamut3,
    ARRI.logC3EI640WideGamut3,
    ARRI.logC3EI800WideGamut3,
    ARRI.logC3EI1000WideGamut3,
    ARRI.logC3EI1280WideGamut3,
    ARRI.logC3EI1600WideGamut3,
    ARRI.logC4WideGamut4,
    BlackmagicDesign.filmGen5WideGamutGen45,
    Canon.canonLogBT709,
    Canon.canonLogCinemaGamut,
    Canon.canonLog2BT709,
    Canon.canonLog2BT2020,
    Canon.canonLog2CinemaGamut,
    Canon.canonLog3BT709,
    Canon.canonLog3BT2020,
    Canon.canonLog3CinemaGamut,
    DJI.dLogDGamutZenmuseX9,
    Fujifilm.fLogFGamut,
    Fujifilm.fLog2FGamut,
    Fujifilm.fLog2CFGamutC,
    GoPro.gpLog2BT2020,
    Insta360.iLog10BitBT2020,
    Leica.lLogBT2020,
    Nikon.nLogBT2020,
    Panasonic.vLogVGamut,
    RED.log3G10WideGamutRGB,
    Sony.sLog3SGamut3,
    Sony.sLog3SGamut3Cine,
  ]

  /// Vendors that contribute at least one selectable LUT input.
  package nonisolated static let lutInputVendors = vendors(in: lutInputOptions)

  /// Built-in complete color spaces in deterministic catalog order.
  package nonisolated static let all: [Self] =
    [Standard.rec709Gamma24] + lutInputOptions + [
      DaVinci.wideGamutIntermediate
    ]

  /// Color spaces that can currently be encoded at a LUT input boundary.
  package nonisolated static let lutContractInputOptions: [Self] = all

  /// Color spaces that can be stored as LUT output metadata.
  ///
  /// Every current catalog entry has an analytic decode back to Farg's linear
  /// working space. Keeping this catalog distinct from LUT Input still lets a
  /// future metadata-only descriptor fail closed until its decode exists.
  package nonisolated static let lutContractOutputOptions: [Self] = all

  /// Returns nonempty vendors for a catalog in the adopted vendor order.
  package nonisolated static func vendors(in catalog: [Self]) -> [Vendor] {
    Vendor.allCases.filter { !$0.colorSpaces(in: catalog).isEmpty }
  }

  /// Resolves a stable persisted identifier against the current catalog.
  package nonisolated static func registered(id: String) -> Self? {
    all.first { $0.id == id }
  }

  /// Whether Farg can create numeric values in this space before a LUT.
  package nonisolated var supportsLUTInputEncoding: Bool {
    self == .Standard.rec709Gamma24
      || self == .DaVinci.wideGamutIntermediate
      || cameraLogSpecification != nil
  }

  /// Whether Farg can decode numeric LUT output back to its linear working space.
  ///
  /// Rec.709 uses the established mastering-space interpretation. Camera Log
  /// descriptors reuse their analytic inverse transfer and gamut transform,
  /// while DaVinci Wide Gamut / Intermediate has a dedicated inverse kernel.
  package nonisolated var supportsLUTOutputDecoding: Bool {
    self == .Standard.rec709Gamma24
      || self == .DaVinci.wideGamutIntermediate
      || cameraLogSpecification != nil
  }
}
