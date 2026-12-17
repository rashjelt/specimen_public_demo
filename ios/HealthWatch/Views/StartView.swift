// Start (4b, the drawing's Start): the templates with the last used one
// chosen (an accent outline, as the phone's chips, 18a), Start workout as the
// one accent fill, Start empty workout as a chip close under it; a refused workout
// first, the ones not on the iPhone yet last.
import HealthCore
import SwiftUI

struct StartView: View {
  @Environment(WatchModel.self) private var model
  /// nil: the first template (the last used one, as the snapshot orders them).
  @State private var chosen: String?

  var body: some View {
    let templates = model.snapshot?.templates ?? []
    let pick = templates.first { $0.id == chosen } ?? templates.first
    let lists = model.startLists
    let lastUsed = WatchGym.lastUsedId(templates)
    WatchList(title: "Gym") {
      ForEach(lists.refused) { UnsentRow(workout: $0).surfaceRow() }
      SaveErrorLine().textRow()
      KeptLines().textRow()
      ForEach(templates) { t in
        Button { chosen = t.id } label: {
          HStack {
            Text(t.name).font(.base).lineLimit(2)
            Spacer(minLength: WatchTheme.gap)
            if t.id == lastUsed {
              Text("last used").font(.xs).foregroundStyle(.secondary)
            }
          }
          .frame(minHeight: WatchTheme.tap)
        }
        .surfaceRow(chosen: t.id == pick?.id)
        .accessibilityAddTraits(t.id == pick?.id ? .isSelected : [])
      }
      if let pick {
        // One row, so the two sit `gap` apart (the user's 2026-11-25: closer);
        // Start empty workout the same pill as Start workout (the user's 2026-11-29).
        VStack(spacing: WatchTheme.gap) {
          Button("Start workout") { model.start(template: pick) }.buttonStyle(WatchFill())
          Button("Start empty workout") { model.start(template: nil) }.buttonStyle(WatchChip(tinted: true, pill: true))
        }
        .buttonRow()
      } else {
        Button("Start empty workout") { model.start(template: nil) }.buttonStyle(WatchFill()).buttonRow()
      }
      ForEach(lists.notSent) {
        UnsentRow(workout: $0).textRow()
      }
    }
  }
}
