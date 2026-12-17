// Step 8b2: the camera behind PhotoCameraView. AVFoundation runs on its own
// queue (starting a session blocks); the preview is the system's preview
// layer, mirrored for the front camera as the Camera app shows it. Photos
// come back as the camera's file (HEIC or JPEG with its orientation tag);
// HealthData's PhotoImage turns, crops, mirrors and encodes them.
import AVFoundation
import SwiftUI

nonisolated final class PhotoCamera: NSObject, @unchecked Sendable, AVCapturePhotoCaptureDelegate {
  let session = AVCaptureSession()
  private let output = AVCapturePhotoOutput()
  private let queue = DispatchQueue(label: "PhotoCamera")
  private var input: AVCaptureDeviceInput?
  private var waiting: CheckedContinuation<Data, Error>?

  enum Failure: Error { case unavailable, noPhoto }

  /// Asks for camera access the first time; false when it isn't allowed.
  static func allowed() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: true
    case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
    default: false
    }
  }

  /// Sets up the camera (front or back) and starts it; false without one.
  func start(front: Bool) async -> Bool {
    await withCheckedContinuation { done in
      queue.async {
        done.resume(returning: self.configure(front: front))
        if !self.session.isRunning { self.session.startRunning() }
      }
    }
  }

  func stop() {
    queue.async { if self.session.isRunning { self.session.stopRunning() } }
  }

  /// The camera's file of one photo.
  func capture() async throws -> Data {
    try await withCheckedThrowingContinuation { done in
      queue.async {
        guard self.input != nil, self.waiting == nil else { return done.resume(throwing: Failure.unavailable) }
        self.waiting = done
        let settings = AVCapturePhotoSettings()
        settings.photoQualityPrioritization = .balanced
        self.output.capturePhoto(with: settings, delegate: self)
      }
    }
  }

  func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
    let result: Result<Data, Error> =
      if let error { .failure(error) } else if let data = photo.fileDataRepresentation() { .success(data) } else {
        .failure(Failure.noPhoto)
      }
    queue.async {
      let done = self.waiting
      self.waiting = nil
      done?.resume(with: result)
    }
  }

  private func configure(front: Bool) -> Bool {
    let position: AVCaptureDevice.Position = front ? .front : .back
    if input?.device.position == position { return true }
    guard
      let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
      let next = try? AVCaptureDeviceInput(device: device)
    else { return false }
    session.beginConfiguration()
    defer { session.commitConfiguration() }
    session.sessionPreset = .photo
    if let input { session.removeInput(input) }
    guard session.canAddInput(next) else { return false }
    session.addInput(next)
    input = next
    if !session.outputs.contains(output), session.canAddOutput(output) { session.addOutput(output) }
    // Portrait: the file is tagged to stand upright.
    if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
      connection.videoRotationAngle = 90
    }
    return true
  }
}

/// The live picture, filling its 3:4 frame.
struct CameraPreview: UIViewRepresentable {
  let session: AVCaptureSession

  final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
  }

  func makeUIView(context: Context) -> PreviewView {
    let view = PreviewView()
    view.preview.session = session
    view.preview.videoGravity = .resizeAspectFill
    view.backgroundColor = .black
    return view
  }

  func updateUIView(_ view: PreviewView, context: Context) {}
}
