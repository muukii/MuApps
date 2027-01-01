import FargMedia
import SwiftUI

#Preview {
  LUTPreviewImageView(
    source: LUTPreviewSampleLibrary.makePreviewSource(),
    lut: nil,
    library: LUTLibrary()
  )
  .environment(LUTPreviewModelStore())
  .padding(50)
}
