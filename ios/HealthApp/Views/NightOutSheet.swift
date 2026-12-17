// Night out's small sheet (substances tab plan step C, the user's pick
// 2026-12-15): opened by the moon button on Substances' title line, it holds
// what sat on the page before: a night that can be resumed, Start a night
// out, Started earlier? and the row to Recent nights.
import HealthCore
import HealthData
import SwiftUI

struct NightOutSheet: View {
  let session: UserSession
  let home: SubstancesHome
  let now: Date
  /// A night started or resumed: the sheet closes and the tab is Night Out.
  let close: () -> Void
  /// The Recent nights row: the sheet closes and the tab pushes the screen.
  let openRecent: () -> Void
  @State private var error: String?
  @State private var confirmDelete = false
  @State private var pickStart = false
  /// The time picked in Started earlier?, saved once its sheet has closed.
  @State private var pickedStart: Double?
  /// The detent: the content's height and the top safe area, as
  /// `DayMarkSheet`. Not a scroll view: with one, iOS keeps the detent the
  /// sheet opened with (Simulator, iOS 27.2).
  @State private var contentHeight: CGFloat = 0
  @State private var safeTop: CGFloat = 0
  @Environment(\.dismiss) private var dismiss
  /// The content starts at the top safe area, the ×'s middle line; with no
  /// title on that line (the user's call 2026-12-15) the first card would
  /// sit beside the ×, so it starts under it: half the 44 pt glass ×, then
  /// 8 pt. The bar's real height can't be read from here (its toolbar item
  /// reports its own coordinates, Simulator iOS 27.2).
  private static let underClose: CGFloat = 22 + 8

  var body: some View {
    let resumable = home.night.flatMap { night in home.resumable(now: now).map { (night: night, ended: $0) } }
    NavigationStack {
      VStack(spacing: 0) {
        if let r = resumable {
          // No bracketed reason for how it ended (the user's call 2026-12-15).
          HStack(spacing: 8) {
            Text("Night out ended \(Format.clock(Timestamp.parse(r.ended.at)!))")
              .font(.sm)
              .foregroundStyle(.secondary)
              .monospacedDigit()
            Spacer(minLength: 4)
            Button("Delete") { confirmDelete = true }
              .buttonStyle(.chip)
              .confirmationDialog(
                "Delete this night out? Past logs stay saved.", isPresented: $confirmDelete, titleVisibility: .visible
              ) {
                Button("Delete night out", role: .destructive) {
                  // Closes on success as Start and Resume do: an open sheet
                  // keeps its height (iOS 27.2), so it would stay too tall.
                  if write({ try $0.deleteNight(id: r.night.row.id) }) { dismiss() }
                }
              }
            Button("Resume") { if write({ try $0.resumeNight(id: r.night.row.id) }) { close() } }
              .buttonStyle(.chipAccent)
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 12)
          .cardBackground()
          .padding(.bottom, 16)
        }
        Button("Start a night out") { if write({ _ = try $0.startNight() }) { close() } }
          .buttonStyle(.accentFillLarge)
        // A link under the main button: its 44 pt tap height is the gap.
        Button { pickStart = true } label: {
          Text("Started earlier?").font(.sm.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        if !home.recent.isEmpty {
          Button(action: openRecent) {
            HStack {
              Text("Recent nights").fontWeight(.medium)
              Spacer()
              ScreenChevron()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .cardBackground()
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .padding(.top, 8)
        }
      }
      .font(.base)
      .padding([.horizontal, .bottom], 16)
      .padding(.top, Self.underClose)
      .frame(maxWidth: .infinity)
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
      .frame(maxHeight: .infinity, alignment: .top)
      .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { safeTop = $0 }
      // No title (the user's call 2026-12-15: the moon was just tapped and
      // the button says it), so VoiceOver names the sheet here.
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Night out")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
      }
      .navigationBarTitleDisplayMode(.inline)
      .containerBackground(Theme.background, for: .navigation)
    }
    .presentationDetents([.height(contentHeight + safeTop)])
    // The save runs once the time sheet has gone: an alert raised while it
    // is still closing can be dropped, and the failure would show nothing.
    .sheet(isPresented: $pickStart, onDismiss: {
      guard let t = pickedStart else { return }
      pickedStart = nil
      if write({ _ = try $0.startNight(at: dateFromMs(t)) }) { close() }
    }) {
      let n = epochMs(Date())
      TimeSheet(title: "Night out started at", min: n - 12 * Stats.hourMs, max: n, defaultMs: n - 30 * 60_000) { t in
        pickedStart = t
        pickStart = false
      } onClose: { pickStart = false }
    }
    // A failure as an alert, not a red card (the user's 1a, 2026-12-15): an
    // open sheet doesn't grow on iOS 27.2, so a card had no room. The shape
    // of the Not logged list's alert.
    .alert(
      Self.failedTitle, isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(error.map { $0.hasPrefix(Self.failedTitle + ": ") ? String($0.dropFirst(Self.failedTitle.count + 2)) : $0 } ?? "")
    }
  }

  private static let failedTitle = "Couldn't save on this phone"

  /// Through `session.save`, as the tab's writes: a failure shows its alert
  /// over the sheet, which stays open; nothing is shown as started.
  private func write(_ change: (LocalDatabase) throws -> Void) -> Bool {
    let saved = session.save(change)
    error = saved.error
    return saved.error == nil
  }
}
