import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import SwiftUI
import Testing

@testable import PhotoEditor

/// What the editor writes to the window's binding, and when: each write is a
/// step of the document's history.
@MainActor
struct EditorSessionTests {

  /// A window-side document that counts writes, as a window that registers an
  /// undo action per write counts them.
  @MainActor
  final class Host {
    var document: ImageEditorDocument
    private(set) var writes = 0

    init(_ document: ImageEditorDocument) {
      self.document = document
    }

    var binding: Binding<ImageEditorDocument> {
      Binding(get: { self.document }, set: { self.document = $0; self.writes += 1 })
    }
  }

  @Test func `Each write is a step of its own`() throws {
    let host = Host(try Fixtures.makeDocument())
    var session = EditorSession(source: host.document.source)

    for value in 1...2 {
      if let next = session.document(after: host.document, change: { $0.feature.effects.exposure = ExposureFeature(ev: Double(value)) }) {
        host.binding.wrappedValue = next
      }
    }

    #expect(host.writes == 2)
    #expect(host.document.history.undoStack == [Fixtures.plain], "The second write commits the first.")
    #expect(host.document.hasUncommittedChanges, "The last write stays uncommitted until the next one.")
    var undone = host.document
    undone.undo()
    #expect(undone.feature == Fixtures.exposure(1))
    undone.undo()
    #expect(undone.feature == Fixtures.plain)
    #expect(undone.canUndo == false)
  }

  @Test func `The previews of a drag are written as one step`() throws {
    let host = Host(try Fixtures.makeDocument())
    var session = EditorSession(source: host.document.source)
    if let next = session.document(after: host.document, change: { $0.feature.effects.saturation = SaturationFeature(value: 0.5) }) {
      host.binding.wrappedValue = next
    }
    let saturated = host.document.feature

    // A drag: a preview for every value, then one write when it ends.
    for value in 1...50 {
      session.previewEdit(over: host.document) { $0.feature.effects.exposure = ExposureFeature(ev: Double(value) / 10) }
    }
    #expect(host.writes == 1, "Previews write nothing.")
    #expect(session.displayedFeature(of: host.document).effects.exposure == ExposureFeature(ev: 5))
    if let next = session.document(after: host.document) {
      host.binding.wrappedValue = next
    }

    #expect(host.writes == 2)
    #expect(host.document.feature.effects.exposure == ExposureFeature(ev: 5))
    #expect(host.document.history.undoStack == [Fixtures.plain])
    #expect(session.liveEdit == nil, "The write consumes the live value.")
    var undone = host.document
    undone.undo()
    #expect(undone.feature == saturated, "One undo takes back the whole drag.")
    undone.undo()
    #expect(undone.feature == Fixtures.plain)
  }

  /// The history keeps the write the window undid back to as a step of its
  /// own, and drops the undone write, as a new edit drops a redo branch.
  @Test func `A write after an undo by the window keeps the earlier write as a step`() throws {
    let opened = try Fixtures.makeDocument()
    var session = EditorSession(source: opened.source)
    let first = try #require(session.document(after: opened) {
      $0.feature.effects.exposure = ExposureFeature(ev: 1)
    })
    let second = try #require(session.document(after: first) {
      $0.feature.effects.exposure = ExposureFeature(ev: 2)
    })
    #expect(second.history.undoStack == [Fixtures.plain])

    // The window's undo manager restores the value before the second write.
    session.noteDocument(first)
    var document = try #require(session.document(after: first) {
      $0.feature.effects.exposure = ExposureFeature(ev: 3)
    })
    #expect(document.history.undoStack == [Fixtures.plain], "The first write is committed: no write continues another.")
    #expect(document.feature == Fixtures.exposure(3))
    document.undo()
    #expect(document.feature == Fixtures.exposure(1))
    document.undo()
    #expect(document.feature == Fixtures.plain)
    #expect(document.history.redoStack == [Fixtures.exposure(3), Fixtures.exposure(1)], "Redo brings back exposure 1, then 3, never 2.")
  }

  @Test func `A restart for another image drops the live value and keeps committing each write`() throws {
    let opened = try Fixtures.makeDocument()
    var session = EditorSession(source: opened.source)
    session.previewEdit(over: opened) { $0.feature.effects.contrast = ContrastFeature(value: 0.2) }
    #expect(session.liveEdit != nil)

    // The window binds the editor to a document of another image.
    let other = EditingDocument(source: try Fixtures.makeImage(), feature: Fixtures.exposure(-1))
    session.noteDocument(other)
    #expect(session.source == other.source)
    #expect(session.liveEdit == nil, "A live value belongs to the image it was shown over.")
    #expect(session.displayedFeature(of: other) == other.feature)

    let first = try #require(session.document(after: other) {
      $0.feature.effects.exposure = ExposureFeature(ev: 1)
    })
    let second = try #require(session.document(after: first) {
      $0.feature.effects.exposure = ExposureFeature(ev: 2)
    })
    #expect(second.history.undoStack == [Fixtures.exposure(-1)], "The second write commits the first.")
  }

  /// A write that changes only the history would register an undo action
  /// that changes nothing visible.
  @Test func `An operation that changes nothing produces no write, not even a commit`() throws {
    var document = try Fixtures.makeDocument()
    document.feature = Fixtures.exposure(1)
    var session = EditorSession(source: document.source)

    let unchanged = session.document(after: document)
    #expect(unchanged == nil)
    let presetCleared = session.document(after: document) { $0.selectFilterPreset(nil) }
    #expect(presetCleared == nil)
    let reset = session.document(afterResetTo: document.edit, of: document)
    #expect(reset == nil)
    let canvasChange = session.document(afterCanvasChange: document, over: document)
    #expect(canvasChange == nil)
    #expect(document.hasUncommittedChanges, "A commit alone is never written.")
  }

  @Test func `A reset drops the live value and is a step of its own`() throws {
    let document = try Fixtures.makeDocument(feature: Fixtures.exposure(1))
    var session = EditorSession(source: document.source)
    session.previewEdit(over: document) { $0.feature.effects.saturation = SaturationFeature(value: 0.5) }

    // A mutating call stays out of `#require`, which would take its receiver
    // as a constant.
    let reset = session.document(afterResetTo: PhotoEdit(feature: Fixtures.plain), of: document)
    var written = try #require(reset)
    #expect(written.feature == Fixtures.plain, "The live value is not written.")
    #expect(session.liveEdit == nil)
    #expect(session.displayedFeature(of: written) == Fixtures.plain)

    written.undo()
    #expect(written.feature == Fixtures.exposure(1))
  }

  @Test func `A canvas change commits the earlier write and keeps a live value`() throws {
    var document = try Fixtures.makeDocument()
    var session = EditorSession(source: document.source)
    document = try #require(session.document(after: document) {
      $0.feature.effects.exposure = ExposureFeature(ev: 1)
    })
    session.previewEdit(over: document) { $0.feature.effects.contrast = ContrastFeature(value: 0.2) }
    let live = session.liveEdit

    var changed = document
    changed.feature.effects.saturation = SaturationFeature(value: 0.5)
    let written = session.document(afterCanvasChange: changed, over: document)
    let next = try #require(written)
    #expect(next.history.undoStack == [Fixtures.plain])
    #expect(next.feature == changed.feature)
    #expect(session.liveEdit == live, "The value in progress stays with its control.")
  }

  // MARK: - RAW

  /// Exposure on a RAW photo writes its development, which the window's
  /// document keeps in the same history as the feature.
  @Test func `A change of a RAW photo's development alone is a write and one step`() throws {
    let host = Host(try Fixtures.makeRAWDocument())
    var session = EditorSession(source: host.document.source)

    for value in 1...9 {
      session.previewEdit(over: host.document) { $0.rawDevelopment?.exposureEV = Float(value) / 10 }
    }
    #expect(host.writes == 0, "Previews write nothing.")
    #expect(session.displayedEdit(of: host.document).rawDevelopment == RAWDevelopment(exposureEV: 0.9))
    #expect(session.displayedFeature(of: host.document) == Fixtures.rawPlain, "The feature stays as it is.")
    if let next = session.document(after: host.document) {
      host.binding.wrappedValue = next
    }

    #expect(host.writes == 1)
    #expect(host.document.rawDevelopment == RAWDevelopment(exposureEV: 0.9))
    #expect(host.document.feature == Fixtures.rawPlain)
    #expect(session.liveEdit == nil)
    var undone = host.document
    undone.undo()
    #expect(undone.rawDevelopment == RAWDevelopment(), "One undo restores the shooting settings.")
    #expect(undone.feature == Fixtures.rawPlain)
    undone.redo()
    #expect(undone.rawDevelopment == RAWDevelopment(exposureEV: 0.9))
  }

  @Test func `An operation that leaves a RAW photo's edit as it is produces no write`() throws {
    let document = try Fixtures.makeRAWDocument(rawDevelopment: RAWDevelopment(exposureEV: 0.9))
    var session = EditorSession(source: document.source)

    let unchanged = session.document(after: document) { $0.edit = document.edit }
    #expect(unchanged == nil)
    let reset = session.document(afterResetTo: document.edit, of: document)
    #expect(reset == nil)
    session.previewEdit(over: document) { $0.rawDevelopment?.exposureEV = 0.9 }
    #expect(session.liveEdit == nil, "A value equal to the document's is not live.")

    let reverted = session.document(afterResetTo: document.revertEdit, of: document)
    let written = try #require(reverted)
    #expect(written.rawDevelopment == RAWDevelopment())
    #expect(written.feature == document.feature)
  }
}
