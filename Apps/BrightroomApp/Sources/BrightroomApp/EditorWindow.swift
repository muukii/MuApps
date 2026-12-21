//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomUI
import Foundation
import ImageIO
import PhotoEditor
import SwiftUI
import UniformTypeIdentifiers

/// A window of the app: a prompt to open an image, then the photo editor of
/// the image opened.
///
/// - Open Image…, in the window and in the File menu, opens the system's file
///   picker. The chosen image replaces the window's image, and the undo
///   actions of the one it replaces go.
/// - The title is the file name without its extension, and the subtitle when
///   the photo was taken, if the file says, and its pixel size.
/// - Each write of the editor registers its reverse with the window's
///   `UndoManager`, so Edit > Undo and Redo walk the editor's operations.
///   AppKit groups the undo actions of one event, so writes made in one event
///   undo together: a value in progress that an action writes first, such as
///   a held slider key when Revert to Original is clicked, is undone with
///   that action.
/// - The window is dark. The editor draws its image column dark and leaves
///   the window's appearance to its host.
struct EditorWindow: View {

  @State private var image: OpenedImage?
  @State private var isImporting = false
  @State private var openFailure: OpenFailure?
  /// What the window's undo actions are registered with, so that a new image
  /// and closing the window remove this window's and no other's.
  @State private var undoTarget = UndoTarget()
  /// Tells this window's Open Image action from other windows'.
  @State private var windowID = UUID()

  @Environment(\.undoManager) private var undoManager

  var body: some View {
    content
      .fileImporter(isPresented: $isImporting, allowedContentTypes: [.image]) { result in
        openFile(result)
      }
      .alert(
        Text("The image could not be opened", comment: "The title of the alert shown when a chosen file cannot be opened."),
        isPresented: Binding {
          openFailure != nil
        } set: { isPresented in
          if isPresented == false {
            openFailure = nil
          }
        },
        presenting: openFailure
      ) { _ in
      } message: { failure in
        Text(failure.message)
      }
      .focusedSceneValue(\.openImage, OpenImageAction(windowID: windowID) { isImporting = true })
      .preferredColorScheme(.dark)
      .onDisappear {
        // The image leaves with the window, and its undo actions with it.
        undoManager?.removeAllActions(withTarget: undoTarget)
      }
      #if DEBUG
      .task {
        await openSampleImageIfRequested()
      }
      #endif
  }

  @ViewBuilder
  private var content: some View {
    if let image = Binding($image) {
      PhotoEditorView(document: undoable(image.document), filterGroups: FilterCatalog.groups)
        .navigationTitle(image.wrappedValue.name)
        .navigationSubtitle(image.wrappedValue.subtitle)
    } else {
      ContentUnavailableView {
        Label {
          Text("No Image", comment: "The heading in a window that shows no photo, above the line that asks the user to open one. The window's title stays the app's name.")
        } icon: {
          Image(systemName: "photo")
        }
      } description: {
        Text("Open an image to edit it.", comment: "What a window that shows no photo asks the user to do.")
      } actions: {
        Button {
          isImporting = true
        } label: {
          Text("Open Image…", comment: "Opens the file picker to choose a photo to edit: the File menu item and the button of a window that shows no photo.")
        }
      }
    }
  }

  /// `document`, with each write registered with the window's `UndoManager`.
  private func undoable(_ document: Binding<ImageEditorDocument>) -> Binding<ImageEditorDocument> {
    Binding {
      document.wrappedValue
    } set: {
      Self.write($0, to: document, undoManager: undoManager, target: undoTarget)
    }
  }

  /// Writes `new` to `document` and registers the write's reverse with
  /// `undoManager`.
  ///
  /// The reverse is registered right here: inside an undo, the `UndoManager`
  /// records it as the redo. Registering from `onChange(of:)` would run after
  /// the undo returned and record a new undo action instead.
  private static func write(
    _ new: ImageEditorDocument,
    to document: Binding<ImageEditorDocument>,
    undoManager: UndoManager?,
    target: UndoTarget
  ) {
    let old = document.wrappedValue
    guard old != new else {
      return
    }
    document.wrappedValue = new
    // Weak: the undo manager owns the action, so the action must not keep
    // the undo manager alive.
    undoManager?.registerUndo(withTarget: target) { [weak undoManager] _ in
      write(old, to: document, undoManager: undoManager, target: target)
    }
  }

  /// Opens the file the picker chose, or shows why it could not.
  private func openFile(_ result: Result<URL, any Error>) {
    do {
      let url = try result.get()
      // The picker grants access to the file only while it is held, and the
      // editor decodes the image later, so read the bytes now.
      let isAccessing = url.startAccessingSecurityScopedResource()
      defer {
        if isAccessing {
          url.stopAccessingSecurityScopedResource()
        }
      }
      try open(Data(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
    } catch {
      openFailure = OpenFailure(error)
    }
  }

  /// Shows `data`, an encoded image named `name`, in place of the window's
  /// image, whose undo actions go. Throws, leaving the window as it is, when
  /// `data` is not an image Brightroom reads.
  private func open(_ data: Data, name: String) throws {
    let source = try SourceImage(data: data)
    undoManager?.removeAllActions(withTarget: undoTarget)
    image = OpenedImage(
      document: ImageEditorDocument(source: source),
      name: name,
      dateTaken: DateTaken(imageData: data)
    )
  }

  #if DEBUG
  /// With `-openSampleImage YES`, opens a generated photo in a window that
  /// shows none, for visual checks: it needs no file, so no file access.
  private func openSampleImageIfRequested() async {
    guard UserDefaults.standard.bool(forKey: "openSampleImage"), image == nil else {
      return
    }
    let data = await SampleImage.makeJPEGData()
    do {
      try open(data, name: "Sample")
    } catch {
      openFailure = OpenFailure(error)
    }
  }
  #endif
}

extension EditorWindow {

  /// The image the window edits, with what its title and subtitle show.
  private struct OpenedImage {

    var document: ImageEditorDocument
    /// The file name without its extension: the window's title.
    let name: String
    let dateTaken: DateTaken?

    /// When the photo was taken, if the file says, and its pixel size, as in
    /// "Nov 2, 2020 at 1:35 PM · 4032 × 3024".
    var subtitle: String {
      let size = document.source.pixelSize
      // No grouping separators: "4032 × 3024", not "4,032 × 3,024".
      let width = Int(size.width).formatted(.number.grouping(.never))
      let height = Int(size.height).formatted(.number.grouping(.never))
      let pixelSize = String(
        localized: "\(width) × \(height)",
        comment: "The photo's pixel size, width × height, in the window's subtitle."
      )
      guard let dateTaken else {
        return pixelSize
      }
      return String(
        localized: "\(dateTaken.formatted) · \(pixelSize)",
        comment: "The window's subtitle: when the photo was taken, then its pixel size."
      )
    }
  }

  /// When a photo was taken, by its camera's clock: EXIF DateTimeOriginal,
  /// otherwise TIFF DateTime.
  ///
  /// A camera records its clock's reading, and only some record the clock's
  /// offset from UTC, so the date is read and shown in one fixed zone: it
  /// reads as the camera recorded it, wherever the window is.
  private struct DateTaken {

    /// EXIF's "2020:11:02 13:35:24".
    private static let exifFormat = Date.ParseStrategy(
      format: "\(year: .defaultDigits):\(month: .twoDigits):\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
      locale: Locale(identifier: "en_US_POSIX"),
      timeZone: .gmt,
      isLenient: false
    )

    /// The clock's reading as a date in GMT, so it is formatted in GMT only.
    private let reading: Date

    /// Nil when the image records no date, or one that does not parse, such
    /// as the zeros of a camera whose clock was never set.
    init?(imageData: Data) {
      guard
        let source = CGImageSourceCreateWithData(imageData as CFData, nil),
        let properties = CGImageSourceCopyPropertiesAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), nil)
          as? [CFString: Any]
      else {
        return nil
      }
      let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
      let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
      guard
        let reading = Self.clockReading(exif?[kCGImagePropertyExifDateTimeOriginal])
          ?? Self.clockReading(tiff?[kCGImagePropertyTIFFDateTime])
      else {
        return nil
      }
      self.reading = reading
    }

    private static func clockReading(_ value: Any?) -> Date? {
      guard let text = value as? String else {
        return nil
      }
      return try? Date(text, strategy: exifFormat)
    }

    /// The date and time in the user's locale, such as "Nov 2, 2020 at
    /// 1:35 PM".
    var formatted: String {
      reading.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: .gmt))
    }
  }

  /// Why an image did not open, as the alert says it.
  private struct OpenFailure {

    let message: String

    init(_ error: any Error) {
      if error is SourceImageError {
        // Brightroom's cases name nothing the user can act on.
        self.message = String(
          localized: "The file may be damaged or use a format Brightroom doesn’t recognize.",
          comment: "The message of the alert shown when a chosen file cannot be read as an image."
        )
      } else {
        self.message = error.localizedDescription
      }
    }
  }

  /// What the window's undo actions are registered with.
  private final class UndoTarget {}
}
