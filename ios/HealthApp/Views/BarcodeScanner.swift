// Food plan step 3 (barcode): the system's data scanner (VisionKit) for
// EAN-13, EAN-8 and UPC codes, in a sheet. The first code that reads as a
// barcode (8 to 14 digits) closes it with a tick; the camera permission is
// asked as the progress photos ask it (PhotoCamera.allowed). The barcode
// audit (2026-11-16): a UPC-E is expanded to the 13 digits the scanner
// gives its UPC-A (Vision has no UPC-A symbology: a UPC-A is read as
// EAN-13 with a leading 0), and a denied camera has an Open Settings button.
import HealthCore
import SwiftUI
import Vision
import VisionKit

struct BarcodeScannerSheet: View {
  let close: () -> Void
  let found: (String) -> Void

  private enum Camera { case asking, ready, denied, unsupported }
  @State private var camera = Camera.asking
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var phase

  var body: some View {
    NavigationStack {
      Group {
        switch camera {
        case .asking: Color.black
        case .ready:
          BarcodeScannerView(active: phase == .active) { code in
            Haptic.tap()
            close()
            found(code)
          }
        case .denied:
          ContentUnavailableView {
            Label("Scanning needs the camera", systemImage: "camera")
          } description: {
            Text("Allow the camera for Specimen in the Settings app.")
          } actions: {
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
          }
        case .unsupported:
          ContentUnavailableView("This phone can't scan barcodes", systemImage: "barcode.viewfinder")
        }
      }
      .ignoresSafeArea(edges: .bottom)
      .inlineTitle("Scan a barcode")
      .closeButton(close)
    }
    .task {
      guard DataScannerViewController.isSupported else { return camera = .unsupported }
      guard await PhotoCamera.allowed() else { return camera = .denied }
      camera = DataScannerViewController.isAvailable ? .ready : .unsupported
    }
  }
}

/// The scanner itself: highlights a code it sees and reports the first
/// valid one once.
///
/// Scanning that didn't read for a while (your find, 2026-11-18): the
/// scanner was started once, before it was on screen, and a failed start
/// was dropped; a code seen before its digits were read was never looked
/// at again; and once iOS paused the camera (another app, a call, the app
/// in the background) nothing started it again. Now the start is tried
/// once the scanner is on screen, again after a failure and whenever the
/// app is back in front, and updated codes are read too.
private struct BarcodeScannerView: UIViewControllerRepresentable {
  /// The app is in front: the camera may run.
  let active: Bool
  let found: (String) -> Void

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])], qualityLevel: .balanced,
      isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
    scanner.delegate = context.coordinator
    return scanner
  }

  func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
    if active { context.coordinator.start(scanner) }
  }

  static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
    coordinator.stop()
    scanner.stopScanning()
  }

  func makeCoordinator() -> Coordinator { Coordinator(found: found) }

  @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    let found: (String) -> Void
    private var done = false
    private var gone = false
    private var starting: Task<Void, Never>?

    init(found: @escaping (String) -> Void) { self.found = found }

    /// Starts the camera once the scanner is on screen; a start that fails
    /// (the camera still busy or the screen not shown yet) is tried again.
    func start(_ scanner: DataScannerViewController) {
      guard !done, !gone, !scanner.isScanning, starting == nil else { return }
      starting = Task { [weak scanner] in
        defer { starting = nil }
        for attempt in 0..<20 {
          guard let scanner, !done, !gone, !scanner.isScanning else { return }
          if scanner.view.window != nil, (try? scanner.startScanning()) != nil { return }
          try? await Task.sleep(for: .milliseconds(attempt == 0 ? 50 : 300))
        }
      }
    }

    func stop() {
      gone = true
      starting?.cancel()
    }

    func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
      read(items, scanner)
    }

    /// A code first seen without its digits gets them in an update.
    func dataScanner(_ scanner: DataScannerViewController, didUpdate items: [RecognizedItem], allItems: [RecognizedItem]) {
      read(items, scanner)
    }

    /// iOS stopped the camera: started again, once it can be.
    func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
      start(scanner)
    }

    private func read(_ items: [RecognizedItem], _ scanner: DataScannerViewController) {
      for item in items {
        guard !done, case .barcode(let b) = item, let read = b.payloadStringValue else { continue }
        let upcE = b.observation.symbology == .upce
        guard let code = upcE ? OpenFoodFacts.upcEToEAN13(read) : read, OpenFoodFacts.isBarcode(code) else { continue }
        done = true
        scanner.stopScanning()
        found(code)
      }
    }
  }
}
