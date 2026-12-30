import Foundation
import StorybookKit
import SwiftUI
import UIKit

/// Development application that presents Tinycurve's compiled `#Preview`
/// declarations through the normal app runtime.
///
/// This executable deliberately owns the complete all-static UI graph. It does
/// not initialize Tinycurve's vault, CloudKit, notification, or sharing runtime,
/// and it is not embedded in the distributable Tinycurve application.
@main
struct TinycurveStorybookApp: App {

  /// An exact-page or catalog request supplied by deterministic launch tooling.
  private let launchRequest = StorybookLaunchRequest(
    arguments: ProcessInfo.processInfo.arguments
  )

  var body: some Scene {
    WindowGroup {
      TinycurveStorybookRoot(launchRequest: launchRequest)
    }
  }
}

/// Chooses between the interactive catalog and a raw, source-qualified page.
///
/// Exact pages use `StorybookViewport` instead of an initial catalog navigation
/// path. This lets previews that own a root `NavigationStack`, such as the Share
/// extension sheet, render without competing with Storybook's navigation stack.
private struct TinycurveStorybookRoot: View {

  /// A root that has already resolved any exact page selector.
  private enum Destination {
    case catalog
    case request(StorybookLaunchRequest)
    case viewport(StorybookViewport)
  }

  private let destination: Destination

  @MainActor
  init(launchRequest: StorybookLaunchRequest?) {
    guard let launchRequest else {
      self.destination = .catalog
      return
    }

    switch launchRequest {
    case .page(let selector):
      let bookStore = BookStore(
        book: Book(title: "Contents") {
          Book.allBookPreviews() ?? []
        }
      )

      do {
        self.destination = .viewport(
          try StorybookViewport(
            bookStore: bookStore,
            selector: selector
          )
        )
      } catch {
        // Storybook owns the visible not-found or ambiguous-page diagnostic.
        self.destination = .request(launchRequest)
      }

    case .catalog, .fullScreenPage, .invalid:
      self.destination = .request(launchRequest)
    }
  }

  var body: some View {
    switch destination {
    case .catalog:
      Storybook()
    case .request(let launchRequest):
      Storybook(launchRequest: launchRequest)
    case .viewport(let viewport):
      viewport
        .overlay(alignment: .topLeading) {
          StorybookPageAccessibilityMarker(
            identifier: viewport.descriptor.accessibilityIdentifier
          )
          .frame(width: 1, height: 1)
          .allowsHitTesting(false)
        }
    }
  }
}

/// Invisible UIKit accessibility element that exposes an exact page identity.
///
/// SwiftUI applies the same identifier inside `StorybookViewport`, but some
/// Simulator hierarchy bridges omit identifiers attached to root containers.
/// This marker gives automation a concrete element without grouping or hiding
/// any accessibility children owned by the rendered preview.
private struct StorybookPageAccessibilityMarker: UIViewRepresentable {

  let identifier: String

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isAccessibilityElement = true
    view.accessibilityIdentifier = identifier
    view.accessibilityLabel = "Storybook page"
    view.accessibilityTraits = .staticText
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: UIView, context: Context) {
    view.accessibilityIdentifier = identifier
  }
}
