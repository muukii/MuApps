#if os(macOS)
  import CoreGraphics

  /// Materializes the native macOS crop before shared output processing.
  ///
  /// Brightroom's Engine and crop UI remain UIKit-only, so the native Mac editor
  /// retains this platform-local pixel selection. iOS and iPadOS must render from
  /// their `EditingStack` instead of calling this type.
  enum NativeImageCropRenderer {

    static func makeSquareImage(
      from sourceImage: CGImage,
      cropRect: CGRect
    ) throws -> CGImage {
      let integralCropRect = squareIntegralCropRect(
        cropRect,
        sourcePixelSize: CGSize(width: sourceImage.width, height: sourceImage.height)
      )
      guard integralCropRect.isNull == false,
        let croppedImage = sourceImage.cropping(to: integralCropRect)
      else {
        throw ImageCropError.outputRenderingFailed
      }

      return croppedImage
    }

    private static func squareIntegralCropRect(
      _ cropRect: CGRect,
      sourcePixelSize: CGSize
    ) -> CGRect {
      guard cropRect.isNull == false,
        cropRect.width.isFinite,
        cropRect.height.isFinite,
        sourcePixelSize.width > 0,
        sourcePixelSize.height > 0
      else {
        return .null
      }

      // `CGImage.cropping(to:)` selects whole pixels. Rounding one square
      // around the intended center avoids a one-pixel width/height mismatch.
      let maximumSide = floor(min(sourcePixelSize.width, sourcePixelSize.height))
      let side = min(max(floor(min(cropRect.width, cropRect.height)), 1), maximumSide)
      let maximumX = sourcePixelSize.width - side
      let maximumY = sourcePixelSize.height - side
      let originX = floor(cropRect.midX - side / 2).clamped(to: 0...maximumX)
      let originY = floor(cropRect.midY - side / 2).clamped(to: 0...maximumY)

      return CGRect(x: originX, y: originY, width: side, height: side)
    }
  }

  extension Comparable {
    fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
      min(max(self, range.lowerBound), range.upperBound)
    }
  }
#endif
