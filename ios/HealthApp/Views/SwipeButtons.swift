// Every row swipe in the app, on iOS's own `.swipeActions` again
// (2026-11-16, the user's choice: Specimen's own swipe the same day felt laggy
// and jumpy on the phone and wasn't iOS's feel). One modifier, so the
// order and the full swipe read the same everywhere.
import SwiftUI

/// One button behind a row.
struct SwipeButton {
  let title: String
  let tint: Color
  let action: () -> Void

  init(_ title: String, tint: Color, action: @escaping () -> Void) {
    self.title = title
    self.tint = tint
    self.action = action
  }
}

extension View {
  /// Buttons at the row's trailing edge, left to right; a long swipe runs
  /// the last (rightmost) one when `fullSwipe`. No buttons: no swipe. Sets
  /// the row's padding (`rowPadding(py)`). No button has the destructive
  /// role: with it iOS removes the row itself and expects one row fewer,
  /// which crashed Recent sessions' newest-12 list (2026-11-11).
  func swipeButtons(_ buttons: [SwipeButton], fullSwipe: Bool = false, py: CGFloat = 12) -> some View {
    rowPadding(py)
      .swipeActions(edge: .trailing, allowsFullSwipe: fullSwipe) {
        // iOS lists them from the edge inwards.
        ForEach(Array(buttons.enumerated().reversed()), id: \.offset) { _, b in
          Button(b.title) {
            Haptic.tap()
            b.action()
          }
          .tint(b.tint)
        }
      }
  }
}
