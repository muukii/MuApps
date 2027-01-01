//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import SwiftUI

/// Explains Färg's LUT output contract and the matching Resolve delivery setup.
struct LUTColorManagementGuideView: View {

  var body: some View {
    List {
      LUTOutputContractSection()
      CameraLogInputSection()
      SupportedCameraLogSection()
      ResolveComparisonSection()
      ColorDifferenceChecksSection()
    }
    .navigationTitle("LUT Color Management")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier("lut-color-management-guide-screen")
  }
}

/// Summarizes the per-LUT contract and current final-delivery boundary.
private struct LUTOutputContractSection: View {

  var body: some View {
    Section {
      LabeledContent("Delivery Metadata") {
        Text(verbatim: "Rec.709 / Gamma 2.4")
          .foregroundStyle(.secondary)
      }

      LabeledContent("Managed LUT Output") {
        Text("Converted to Rec.709")
          .foregroundStyle(.secondary)
      }

      LabeledContent("Unmanaged LUT Output") {
        Text("Numeric Pass-Through")
          .foregroundStyle(.secondary)
      }

      LabeledContent("Export Metadata") {
        Text(verbatim: "NCLC 1-1-1")
          .fontDesign(.monospaced)
          .foregroundStyle(.secondary)
      }
    } header: {
      Text("Färg LUT Output")
    } footer: {
      VStack(alignment: .leading, spacing: 8) {
        Text(
          "LUT files do not reliably declare their Input or Output. Each boundary can be managed independently; new LUTs begin with both values Unmanaged."
        )
        Text(
          "An Unmanaged LUT remains selectable. Färg passes numeric values directly at every Unmanaged handoff and discloses that the result may differ from the LUT author's intended color pipeline."
        )
        Text(
          "Input chooses either DaVinci Intermediate CST or Base LUT preparation before the optional Look LUT. Differing managed boundaries after that first preparation bridge through Färg's linear working space before Rec.709 delivery; an Unmanaged final output is not color-matched."
        )
        Text(
          "For a managed final output, the delivery transform is a technical transfer-and-gamut conversion. It adds no manufacturer display look, OOTF, or tone mapping, so highlights or appearance can differ from the LUT maker's intended pipeline."
        )
      }
    }
  }
}

/// Explains the analytic input transform and the separate media-range contract.
private struct CameraLogInputSection: View {

  var body: some View {
    Section {
      Label {
        Text(
          "DaVinci Intermediate uses the selected Video Input as its CST input, decodes that transfer and gamut before adjustments, then prepares DaVinci Wide Gamut / Intermediate for Look."
        )
      } icon: {
        Image(systemName: "camera.aperture")
      }

      Label {
        Text(
          "Base LUT is the alternative input strategy. It preserves but does not apply Video Input, and sends source numeric values to Base without an implicit managed conversion."
        )
      } icon: {
        Image(systemName: "display")
      }

      Label {
        Text(
          "A Base LUT's managed Input documents what it expects but does not trigger an initial encode. Managed boundaries after Base are bridged explicitly; Unmanaged boundaries never trigger an inferred transform."
        )
      } icon: {
        Image(systemName: "circle.lefthalf.filled")
      }

      Label {
        Text(
          "Video or Full Data Levels are decoded from the media separately. LUT Input cannot repair incorrect or missing range metadata."
        )
      } icon: {
        Image(systemName: "arrow.left.and.right")
      }
    } header: {
      Text("Camera Log Input")
    } footer: {
      Text(
        "The source decode and managed grade transforms are scene-referred. A managed final Rec.709 transform is technical and adds no manufacturer display look, OOTF, or tone mapping; an Unmanaged final boundary preserves numeric values instead."
      )
    }
  }
}

/// Lists every specification-backed transfer and gamut combination Färg offers.
private struct SupportedCameraLogSection: View {

  var body: some View {
    Section {
      ForEach(ColorSpaceDescriptor.lutInputVendors) { vendor in
        DisclosureGroup {
          ForEach(vendor.lutInputColorSpaces) { colorSpace in
            Text(colorSpace.name)
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
        } label: {
          Text(vendor.name)
        }
      }
    } header: {
      Text("Supported Camera Log")
    } footer: {
      VStack(alignment: .leading, spacing: 8) {
        Text(
          "Choose the exact transfer, gamut, and product or EI variant recorded by the camera. Similarly named profiles are not assumed to be compatible."
        )
        Text(
          "Generic LogC3, ARRI WVO LogC4, Sony S-Log2, and DJI D-Log M, D-Log 2, or D-Cinelike are intentionally not included: they are EI-specific, transport-only, lack a currently verified complete official analytic contract, or are distinct encodings."
        )
      }
    }
  }
}

/// Lists the Resolve settings required for a like-for-like Färg comparison.
private struct ResolveComparisonSection: View {

  var body: some View {
    Section("DaVinci Resolve") {
      ResolveComparisonStep(
        number: 1,
        title: "Match the output transform",
        detail:
          "The final CST or managed output must produce display-referred SDR Rec.709."
      )

      ResolveComparisonStep(
        number: 2,
        title: "Set the delivery tags",
        detail:
          "In Deliver > Advanced Settings, set Color Space Tag and Gamma Tag to Rec.709."
      )

      ResolveComparisonStep(
        number: 3,
        title: "Verify NCLC 1-1-1",
        detail:
          "The rendered file should use Rec.709 primaries, transfer, and matrix. NCLC 1-2-1 leaves the transfer function unspecified and does not match Färg's delivery contract."
      )
    }
  }
}

/// Displays one ordered item in the Resolve comparison checklist.
private struct ResolveComparisonStep: View {

  let number: Int
  let title: LocalizedStringResource
  let detail: LocalizedStringResource

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Text(number, format: .number)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .frame(width: 24, height: 24)
        .background(.tint, in: Circle())
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.body.weight(.medium))
        Text(detail)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

/// Separates metadata, pixel transforms, and Photos poster-frame behavior.
private struct ColorDifferenceChecksSection: View {

  var body: some View {
    Section("If the image still differs") {
      Label {
        Text(
          "Tags describe rendered pixels; they do not transform them. Check the final CST or Output Color Space if contrast still differs."
        )
      } icon: {
        Image(systemName: "tag")
      }

      Label {
        Text(
          "Use matching Data Levels. A Full and Video range mismatch changes contrast."
        )
      } icon: {
        Image(systemName: "slider.horizontal.3")
      }

      Label {
        Text(
          "Photos thumbnails can differ from video playback. Compare the video during playback."
        )
      } icon: {
        Image(systemName: "play.rectangle")
      }
    }
  }
}

#Preview("LUT Color Management") {
  NavigationStack {
    LUTColorManagementGuideView()
  }
}
