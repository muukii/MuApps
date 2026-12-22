# PhotoCarouselDemo

The app opens directly into the shared SwiftUI PhotoCarousel. The three
bundled Brightroom samples have portrait, landscape and square aspect ratios.
The dots at the bottom track the selected image. No camera, network or photo
library access is required.

- At fit, swipe horizontally one photo at a time. Pages have a 16-point
  gap and reset to fit when they appear.
- Pinch while moving both fingers to scale and pan in one gesture. Lifting
  the fingers keeps the final position within the image bounds.
- When zoomed, drag to pan or flick for a short glide with fast deceleration.
  The photo bounces at the edges. Touch to stop the glide or pinch to zoom
  while it is moving.
- Pinching starts from the image's current position when the gesture is
  recognized. Moving the pinch center pans the image. After the pinch,
  drag with one finger to continue panning while zoomed.
- Double-tap to switch between fit and 2.5×. Pinch up to 5× or drag the
  enlarged image. Returning to fit restores paging.
