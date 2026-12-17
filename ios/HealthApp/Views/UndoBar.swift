// The bar at the bottom after a one-tap log: "<what> logged" and Undo, for
// 15 seconds. Substances' taps and Body's grey-number Log weight (step 4C).
import SwiftUI

/// What the bar offers to take back. `undo` returns false when it failed
/// (the screen shows its red line), and the bar stays.
struct UndoOffer {
  let id: String
  let text: String
  let at = Date()
  let undo: () -> Bool
}

struct UndoBar: View {
  @Binding var offer: UndoOffer?
  /// Undo stays offered this long after a log.
  static let seconds = 15.0
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    Group {
      if let u = offer, Date().timeIntervalSince(u.at) < Self.seconds {
        HStack {
          Text(u.text).font(.sm.weight(.medium)).lineLimit(1)
          Spacer()
          Button {
            if u.undo(), offer?.id == u.id { offer = nil }
          } label: {
            // A 44 pt tap, not just the word's height.
            Text("Undo").fontWeight(.semibold)
              .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
          }
          .padding(.vertical, -12)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
        .padding(.bottom, 8)
        .task(id: u.id) {
          try? await Task.sleep(for: .seconds(max(0, Self.seconds - Date().timeIntervalSince(u.at))))
          if offer?.id == u.id { offer = nil }
        }
      }
    }
    // The sleep may not run while the app is away: on return, a stale
    // offer goes.
    .onChange(of: scenePhase) { _, phase in
      if phase == .active, let u = offer, Date().timeIntervalSince(u.at) >= Self.seconds { offer = nil }
    }
  }
}
