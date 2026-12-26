import BrightroomEngine
import BrightroomUI
import MuAppRuntime
import SwiftUI
import UniformTypeIdentifiers

/// Opens an image and shows it in Brightroom's canvas.
struct ContentView: View {

  let loader: ImageDocumentLoader

  @State private var document: ImageEditorDocument?
  @State private var isImporting = false
  @State private var openFailure: OpenFailure?

  var body: some View {
    content
      .toolbar {
        Button("Open Image…", systemImage: "photo.badge.plus") {
          isImporting = true
        }
        .keyboardShortcut("o")
      }
      .fileImporter(isPresented: $isImporting, allowedContentTypes: [.image]) { result in
        open(result)
      }
      .alert(
        "The image could not be opened",
        isPresented: Binding(
          get: { openFailure != nil },
          set: { if $0 == false { openFailure = nil } }
        ),
        presenting: openFailure
      ) { _ in
      } message: { failure in
        Text(failure.message)
      }
  }

  @ViewBuilder
  private var content: some View {
    if let document = Binding($document) {
      ImageEditorCanvas(document: document)
        .editingTarget(nil)
        .ignoresSafeArea()
    } else {
      ContentUnavailableView {
        Label("No Image", systemImage: "photo")
      } description: {
        Text("Open an image to view it.")
      } actions: {
        Button("Open Image…") {
          isImporting = true
        }
      }
    }
  }

  private func open(_ result: Result<URL, any Error>) {
    do {
      document = try loader.open(result.get())
    } catch {
      openFailure = OpenFailure(message: error.localizedDescription)
    }
  }
}

@MainActor
final class ImageDocumentLoader: AppInstance {
  let context: AppContext

  init(context: AppContext) {
    self.context = context
  }

  func open(_ url: URL) throws -> ImageEditorDocument {
    // The picker grants access to the file only while it is held, and the
    // canvas decodes the image later, so read the bytes now.
    let isAccessing = url.startAccessingSecurityScopedResource()
    defer {
      if isAccessing {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let data = try Data(contentsOf: url)
    return ImageEditorDocument(source: try SourceImage(data: data))
  }
}

private struct OpenFailure {
  var message: String
}
