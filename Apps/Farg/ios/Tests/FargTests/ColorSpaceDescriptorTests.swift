import Testing

@testable import Farg
@testable import FargMedia

@Suite("Color-space descriptor catalog")
struct ColorSpaceDescriptorTests {

  @Test
  func transferFunctionsPreserveTheAdoptedLogCatalog() {
    let adoptedCameraLogs = [
      ColorTransferFunctionDescriptor.Apple.appleLog,
      ColorTransferFunctionDescriptor.Apple.appleLog2,
      ColorTransferFunctionDescriptor.ARRI.logC3,
      ColorTransferFunctionDescriptor.ARRI.logC4,
      ColorTransferFunctionDescriptor.BlackmagicDesign.blackmagicFilm,
      ColorTransferFunctionDescriptor.BlackmagicDesign.blackmagicFilmGen5,
      ColorTransferFunctionDescriptor.Canon.canonLog,
      ColorTransferFunctionDescriptor.Canon.canonLog2,
      ColorTransferFunctionDescriptor.Canon.canonLog3,
      ColorTransferFunctionDescriptor.DJI.dLog,
      ColorTransferFunctionDescriptor.Fujifilm.fLog,
      ColorTransferFunctionDescriptor.Fujifilm.fLog2,
      ColorTransferFunctionDescriptor.Fujifilm.fLog2C,
      ColorTransferFunctionDescriptor.GoPro.gpLog2,
      ColorTransferFunctionDescriptor.Insta360.iLog,
      ColorTransferFunctionDescriptor.Leica.lLog,
      ColorTransferFunctionDescriptor.Nikon.nLog,
      ColorTransferFunctionDescriptor.Panasonic.vLog,
      ColorTransferFunctionDescriptor.RED.log3G10,
      ColorTransferFunctionDescriptor.RED.redlogFilm,
      ColorTransferFunctionDescriptor.Samsung.samsungLog,
      ColorTransferFunctionDescriptor.Sony.sLog,
      ColorTransferFunctionDescriptor.Sony.sLog2,
      ColorTransferFunctionDescriptor.Sony.sLog3,
    ]

    #expect(
      adoptedCameraLogs.map(\.name) == [
        "Apple Log",
        "Apple Log 2",
        "ARRI LogC3",
        "ARRI LogC4",
        "Blackmagic Design Film",
        "Blackmagic Design Film Gen 5",
        "Canon Log",
        "Canon Log 2",
        "Canon Log 3",
        "DJI D-Log",
        "Fujifilm F-Log",
        "Fujifilm F-Log2",
        "Fujifilm F-Log2 C",
        "GoPro GP-Log2",
        "Insta360 I-Log",
        "Leica L-Log",
        "Nikon N-Log",
        "Panasonic V-Log",
        "RED Log3G10",
        "REDlogFilm",
        "Samsung Log",
        "Sony S-Log",
        "Sony S-Log2",
        "Sony S-Log3",
      ]
    )
    #expect(
      ColorTransferFunctionDescriptor.all
        == [ColorTransferFunctionDescriptor.Standard.gamma24]
        + adoptedCameraLogs
        + [ColorTransferFunctionDescriptor.DaVinci.intermediate]
    )
  }

  @Test
  func completeColorSpacesReferenceBuiltInComponents() {
    let transfers = Set(ColorTransferFunctionDescriptor.all)
    let gamuts = Set(ColorGamutDescriptor.all)

    #expect(
      ColorSpaceDescriptor.all.allSatisfy {
        transfers.contains($0.transferFunction) && gamuts.contains($0.gamut)
      }
    )
  }

  @Test
  func builtInCatalogsHaveStableUniqueIdentityAndNames() {
    let catalogs = [
      (
        ids: ColorTransferFunctionDescriptor.all.map(\.id),
        names: ColorTransferFunctionDescriptor.all.map(\.name)
      ),
      (
        ids: ColorGamutDescriptor.all.map(\.id),
        names: ColorGamutDescriptor.all.map(\.name)
      ),
      (
        ids: ColorSpaceDescriptor.all.map(\.id),
        names: ColorSpaceDescriptor.all.map(\.name)
      ),
    ]

    for catalog in catalogs {
      #expect(Set(catalog.ids).count == catalog.ids.count)
      #expect(Set(catalog.names).count == catalog.names.count)
    }
  }

  @Test
  func completeColorSpacesHaveStablePersistableIdentityAndOrder() {
    #expect(
      ColorSpaceDescriptor.all.map(\.id) == [
        "color-space.standard.rec-709.gamma-2-4",
        "color-space.apple.log.bt-2020",
        "color-space.apple.log-2.wide-gamut",
        "color-space.arri.log-c3.wide-gamut-3.ei-160",
        "color-space.arri.log-c3.wide-gamut-3.ei-200",
        "color-space.arri.log-c3.wide-gamut-3.ei-250",
        "color-space.arri.log-c3.wide-gamut-3.ei-320",
        "color-space.arri.log-c3.wide-gamut-3.ei-400",
        "color-space.arri.log-c3.wide-gamut-3.ei-500",
        "color-space.arri.log-c3.wide-gamut-3.ei-640",
        "color-space.arri.log-c3.wide-gamut-3.ei-800",
        "color-space.arri.log-c3.wide-gamut-3.ei-1000",
        "color-space.arri.log-c3.wide-gamut-3.ei-1280",
        "color-space.arri.log-c3.wide-gamut-3.ei-1600",
        "color-space.arri.log-c4.wide-gamut-4",
        "color-space.blackmagic-design.film-gen-5.wide-gamut",
        "color-space.canon.log.bt-709",
        "color-space.canon.log.cinema-gamut",
        "color-space.canon.log-2.bt-709",
        "color-space.canon.log-2.bt-2020",
        "color-space.canon.log-2.cinema-gamut",
        "color-space.canon.log-3.bt-709",
        "color-space.canon.log-3.bt-2020",
        "color-space.canon.log-3.cinema-gamut",
        "color-space.dji.d-log.d-gamut.zenmuse-x9",
        "color-space.fujifilm.f-log.f-gamut",
        "color-space.fujifilm.f-log-2.f-gamut",
        "color-space.fujifilm.f-log-2-c.f-gamut-c",
        "color-space.gopro.gp-log-2.bt-2020",
        "color-space.insta360.i-log-10-bit.bt-2020",
        "color-space.leica.l-log.bt-2020",
        "color-space.nikon.n-log.bt-2020",
        "color-space.panasonic.v-log.v-gamut",
        "color-space.red.log3g10.wide-gamut-rgb",
        "color-space.sony.s-log-3.s-gamut-3",
        "color-space.sony.s-log-3.s-gamut-3-cine",
        "color-space.davinci.wide-gamut.intermediate",
      ]
    )
    #expect(
      ColorSpaceDescriptor.all.map(\.name) == [
        "Rec.709 / Gamma 2.4",
        "Apple Log / BT.2020",
        "Apple Log 2 / Apple Wide Gamut",
        "ARRI LogC3 / AWG3 (EI 160)",
        "ARRI LogC3 / AWG3 (EI 200)",
        "ARRI LogC3 / AWG3 (EI 250)",
        "ARRI LogC3 / AWG3 (EI 320)",
        "ARRI LogC3 / AWG3 (EI 400)",
        "ARRI LogC3 / AWG3 (EI 500)",
        "ARRI LogC3 / AWG3 (EI 640)",
        "ARRI LogC3 / AWG3 (EI 800)",
        "ARRI LogC3 / AWG3 (EI 1000)",
        "ARRI LogC3 / AWG3 (EI 1280)",
        "ARRI LogC3 / AWG3 (EI 1600)",
        "ARRI LogC4 / AWG4",
        "Blackmagic Film Gen 5 / Wide Gamut",
        "Canon Log / BT.709",
        "Canon Log / Cinema Gamut",
        "Canon Log 2 / BT.709",
        "Canon Log 2 / BT.2020",
        "Canon Log 2 / Cinema Gamut",
        "Canon Log 3 / BT.709",
        "Canon Log 3 / BT.2020",
        "Canon Log 3 / Cinema Gamut",
        "DJI D-Log / D-Gamut (Zenmuse X9)",
        "Fujifilm F-Log / F-Gamut",
        "Fujifilm F-Log2 / F-Gamut",
        "Fujifilm F-Log2 C / F-Gamut C",
        "GoPro GP-Log2 / BT.2020",
        "Insta360 I-Log (10-bit) / BT.2020",
        "Leica L-Log / BT.2020",
        "Nikon N-Log / BT.2020",
        "Panasonic V-Log / V-Log L / V-Gamut",
        "RED Log3G10 / REDWideGamutRGB",
        "Sony S-Log3 / S-Gamut3",
        "Sony S-Log3 / S-Gamut3.Cine",
        "DaVinci Wide Gamut / Intermediate",
      ]
    )
  }

  @Test
  func colorSpacesKeepExplicitVendorDisplayNames() {
    #expect(
      ColorSpaceDescriptor.DaVinci.wideGamutIntermediate
        == ColorSpaceDescriptor(
          id: "color-space.davinci.wide-gamut.intermediate",
          name: "DaVinci Wide Gamut / Intermediate",
          vendor: .daVinci,
          transferFunction:
            ColorTransferFunctionDescriptor.DaVinci.intermediate,
          gamut: ColorGamutDescriptor.DaVinci.wideGamut
        )
    )
    #expect(
      ColorSpaceDescriptor.Sony.sLog3SGamut3Cine.name
        == "Sony S-Log3 / S-Gamut3.Cine"
    )
  }

  @Test
  func everyCurrentContractOutputHasAnAnalyticDecode() {
    let unsupportedOutputs = ColorSpaceDescriptor.lutContractOutputOptions
      .filter { !$0.supportsLUTOutputDecoding }
    #expect(unsupportedOutputs.isEmpty)
  }

  @Test
  func arbitraryCatalogsGroupByStableVendorAndDescriptorOrder() {
    let catalog: [ColorSpaceDescriptor] = [
      .Sony.sLog3SGamut3Cine,
      .Apple.appleLog2WideGamut,
      .Sony.sLog3SGamut3,
      .DaVinci.wideGamutIntermediate,
    ]

    #expect(
      ColorSpaceDescriptor.vendors(in: catalog) == [
        .apple,
        .daVinci,
        .sony,
      ]
    )
    #expect(
      ColorSpaceDescriptor.Vendor.sony.colorSpaces(in: catalog) == [
        .Sony.sLog3SGamut3Cine,
        .Sony.sLog3SGamut3,
      ]
    )
  }

}
