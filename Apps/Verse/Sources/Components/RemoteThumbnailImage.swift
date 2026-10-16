import SwiftUI

#if os(iOS)
import AsyncMultiplexImage
import AsyncMultiplexImage_Nuke
#endif

/// A remote thumbnail that fills the frame its caller gives it.
///
/// iOS keeps the Nuke-backed `AsyncMultiplexImage` pipeline. That package is
/// UIKit-only, so native macOS loads through `AsyncImage` and the shared URL
/// cache instead.
struct RemoteThumbnailImage: View {
  let url: URL

  var body: some View {
    #if os(iOS)
    AsyncMultiplexImageNuke(imageRepresentation: .remote(.init(constant: url)))
      .aspectRatio(contentMode: .fill)
    #else
    AsyncImage(url: url) { image in
      image
        .resizable()
        .aspectRatio(contentMode: .fill)
    } placeholder: {
      Color.secondary.opacity(0.15)
    }
    #endif
  }
}
