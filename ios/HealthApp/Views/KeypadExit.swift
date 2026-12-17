// The ways out of a keypad on a tab (Body's weight): a
// Done pill above it, and a tap anywhere outside a field. A number keypad
// has no key that closes it, and the app's own auto-hide (`NumberFields`)
// only runs after a digit is typed.
import SwiftUI
import UIKit

/// Goes in a screen's bottom overlay. The pill is the app's own: a tab hides
/// its navigation bar, and iOS then shows no keyboard toolbar (seen in the
/// Simulator, 2026-11-25).
struct KeypadExit: View {
  @State private var shown = false

  var body: some View {
    HStack {
      Spacer()
      if shown {
        DonePill { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
          .padding(.horizontal)
          .padding(.bottom, 8)
      }
    }
    // Takes no taps itself: the strip beside the pill would else swallow a
    // tap on a field just above the keypad (the reviewer's find, 2026-11-25).
    .background(TapOutsideCloses().allowsHitTesting(false))
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in shown = true }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in shown = false }
  }
}

/// iOS's own glass pill.
private struct DonePill: View {
  let action: () -> Void

  // Large: the regular size is under the 44 pt tap height.
  var body: some View {
    Button("Done", action: action).fontWeight(.semibold).controlSize(.large).buttonStyle(.glass)
  }
}

/// A tap outside a text field closes the keypad, while this is on screen.
/// On the window, not a SwiftUI gesture: that one also fires for a tap on a
/// field, and closed the keypad the tap had just opened.
private struct TapOutsideCloses: UIViewRepresentable {
  func makeUIView(context: Context) -> Probe {
    let probe = Probe()
    probe.isUserInteractionEnabled = false
    return probe
  }
  func updateUIView(_ view: Probe, context: Context) {}

  final class Probe: UIView, UIGestureRecognizerDelegate {
    private weak var host: UIWindow?
    private lazy var tap: UITapGestureRecognizer = {
      let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
      // The tap still reaches what was tapped (a button, a row).
      tap.cancelsTouchesInView = false
      tap.delegate = self
      return tap
    }()

    override func didMoveToWindow() {
      super.didMoveToWindow()
      host?.removeGestureRecognizer(tap)
      host = window
      window?.addGestureRecognizer(tap)
    }

    @objc private func tapped() { host?.endEditing(true) }

    /// Not for a tap on a field: from one field to the next the keypad stays.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
      var view = touch.view
      while let v = view {
        if v is UITextField || v is UITextView { return false }
        view = v.superview
      }
      return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer)
      -> Bool
    { true }
  }
}
