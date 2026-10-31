import SwiftUI
import Viewfinder

private enum Lab: Hashable, CaseIterable {
  case simple
  case pro

  var title: String {
    switch self {
    case .simple: "Simple"
    case .pro: "Pro"
    }
  }
}

/// Which `CameraSource` the labs build their camera with. `Simulated` lets a device or a Mac
/// run the test-pattern camera instead of its hardware.
enum SourceChoice: Hashable, CaseIterable, Identifiable {
  case automatic
  case simulated

  var id: Self { self }

  var title: String {
    switch self {
    case .automatic: "Automatic"
    case .simulated: "Simulated"
    }
  }

  var cameraSource: CameraSource {
    switch self {
    case .automatic: .automatic
    case .simulated: .simulated(CameraSimulation())
    }
  }
}

struct RootView: View {
  @State private var sourceChoice = SourceChoice.automatic

  var body: some View {
    NavigationStack {
      List(Lab.allCases, id: \.self) { lab in
        NavigationLink(lab.title, value: lab)
      }
      .navigationTitle("ViewfinderLab")
      .toolbar { SourcePicker(choice: $sourceChoice) }
      .navigationDestination(for: Lab.self) { lab in
        LabScreen(lab: lab, sourceChoice: $sourceChoice)
      }
    }
  }
}

/// A lab screen keyed by the source, so choosing another source builds a new `Camera`.
private struct LabScreen: View {
  let lab: Lab
  @Binding var sourceChoice: SourceChoice

  var body: some View {
    screen
      .id(sourceChoice)
      .navigationTitle(lab.title)
      .toolbar { SourcePicker(choice: $sourceChoice) }
  }

  @ViewBuilder
  private var screen: some View {
    switch lab {
    case .simple: PhotoCaptureView(source: sourceChoice.cameraSource)
    case .pro: FilCameraScreen(source: sourceChoice.cameraSource)
    }
  }
}

private struct SourcePicker: ToolbarContent {
  @Binding var choice: SourceChoice

  var body: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Picker("Camera Source", selection: $choice) {
        ForEach(SourceChoice.allCases) { choice in
          Text(choice.title).tag(choice)
        }
      }
      .pickerStyle(.menu)
    }
  }
}

#Preview {
  RootView()
}
