@preconcurrency import AVFoundation
import SwiftUI
import UIKit

/// The live camera feed at the photo's 3:4 framing, reporting taps for focus
/// and exposure.
///
/// Show it only once the model is running: attaching the preview layer to a
/// configured session creates its connection immediately, so the portrait
/// rotation applies from the first frame.
public struct CameraPreview: View {

  private let model: CameraModel
  private let onTap: @MainActor (_ location: CGPoint, _ devicePoint: CGPoint) -> Void

  /// - Parameter onTap: Receives the tap location in the preview's
  ///   coordinate space and the matching point in the device's normalized
  ///   coordinate space, ready for `CameraModel.focusAndExpose(at:)`.
  public init(
    model: CameraModel,
    onTap: @escaping @MainActor (_ location: CGPoint, _ devicePoint: CGPoint) -> Void
  ) {
    self.model = model
    self.onTap = onTap
  }

  public var body: some View {
    PreviewLayerView(
      session: model.captureService.session,
      videoOutput: model.captureService.videoOutput,
      format: model.format,
      device: model.connectedCamera.flatMap { model.captureService.cameraDevices[$0] },
      onTap: onTap
    )
  }
}

private struct PreviewLayerView: UIViewRepresentable {

  let session: AVCaptureSession
  let videoOutput: AVCaptureVideoDataOutput
  let format: CaptureFormat?
  let device: AVCaptureDevice?
  let onTap: @MainActor (CGPoint, CGPoint) -> Void

  func makeUIView(context: Context) -> PreviewUIView {
    let view = PreviewUIView()
    view.onTap = onTap
    return view
  }

  static func dismantleUIView(_ view: PreviewUIView, coordinator: ()) {
    view.detachGrade()
  }

  func updateUIView(_ uiView: PreviewUIView, context: Context) {
    uiView.attach(session: session, device: device)
    if A11Preview.isEnabled {
      uiView.updateGrade(output: videoOutput, format: format)
    }
    uiView.onTap = onTap
  }
}

private final class PreviewUIView: UIView {

  override static var layerClass: AnyClass {
    AVCaptureVideoPreviewLayer.self
  }

  var onTap: (@MainActor (CGPoint, CGPoint) -> Void)?

  private var previewLayer: AVCaptureVideoPreviewLayer {
    layer as! AVCaptureVideoPreviewLayer
  }

  private weak var videoOutput: AVCaptureVideoDataOutput?
  private var grade: A11Preview?
  private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
  private var rotationObservation: NSKeyValueObservation?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .black
    registerForTraitChanges([UITraitDisplayScale.self]) { (view: PreviewUIView, _) in
      view.setNeedsLayout()
    }
    // The container already has the photo's aspect ratio, so fitting shows
    // exactly the frame that will be captured.
    previewLayer.videoGravity = .resizeAspect
    let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    addGestureRecognizer(tap)
    if A11Preview.isEnabled {
      let compare = UILongPressGestureRecognizer(target: self, action: #selector(compare(_:)))
      compare.minimumPressDuration = 0.3
      addGestureRecognizer(compare)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    grade?.layout(in: bounds, scale: traitCollection.displayScale)
  }

  func detachGrade() {
    if let grade, videoOutput?.sampleBufferDelegate === grade {
      videoOutput?.setSampleBufferDelegate(nil, queue: nil)
    }
    grade?.layer.removeFromSuperlayer()
    grade = nil
    videoOutput = nil
  }

  func updateGrade(output: AVCaptureVideoDataOutput, format: CaptureFormat?) {
    guard case .proRAW = format else {
      detachGrade()
      return
    }
    guard grade == nil, let device = MTLCreateSystemDefaultDevice() else { return }
    let renderer = A11Preview(device: device) { [weak self] visible in
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      self?.grade?.layer.opacity = visible ? 1 : 0
      CATransaction.commit()
    }
    guard let preview = renderer else { return }
    videoOutput = output
    grade = preview
    preview.layout(in: bounds, scale: traitCollection.displayScale)
    layer.addSublayer(preview.layer)
    output.setSampleBufferDelegate(preview, queue: preview.queue)
  }

  @objc private func compare(_ gesture: UILongPressGestureRecognizer) {
    grade?.layer.isHidden = gesture.state == .began || gesture.state == .changed
  }

  func attach(session: AVCaptureSession, device: AVCaptureDevice?) {
    if previewLayer.session !== session {
      previewLayer.session = session
    }

    guard rotationCoordinator?.device !== device else { return }
    rotationObservation = nil
    rotationCoordinator = nil
    guard let device else { return }

    let coordinator = AVCaptureDevice.RotationCoordinator(
      device: device,
      previewLayer: previewLayer
    )
    rotationCoordinator = coordinator
    applyPreviewRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
    rotationObservation = coordinator.observe(
      \.videoRotationAngleForHorizonLevelPreview,
      options: [.new]
    ) { [weak self] coordinator, _ in
      let angle = coordinator.videoRotationAngleForHorizonLevelPreview
      Task { @MainActor [weak self] in
        self?.applyPreviewRotation(angle)
      }
    }
  }

  private func applyPreviewRotation(_ angle: CGFloat) {
    guard
      let connection = previewLayer.connection,
      connection.isVideoRotationAngleSupported(angle)
    else {
      return
    }
    connection.videoRotationAngle = angle
  }

  @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
    let location = recognizer.location(in: self)
    let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: location)
    onTap?(location, devicePoint)
  }
}
