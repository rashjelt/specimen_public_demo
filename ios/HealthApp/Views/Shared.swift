// Small pieces several screens repeat: the list every screen is (Specimen's
// colours and 16 pt gap; its buttons and segmented control in
// ButtonStyles.swift), the two
// backgrounds (a card, a chip or field fill), the title and Cancel/Save
// buttons of a sheet, and the label + number row of a form.
import SwiftUI

/// Every screen's List: `Theme`'s background behind its cards, its surface
/// for each row (a tab and a sheet alike; iOS would draw a sheet's rows
/// lighter) and 16 pt between cards (iOS's is ~35 pt). A row that sets its
/// own `listRowBackground` keeps it. Text is 16 unless a view sets its own
/// size. A row's height is its padding (`rowPadding`, 12 unless a row sets
/// its own), no 44 pt minimum.
struct CardList<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    List {
      Group { content }.listRowBackground(Theme.surface).rowPadding(12)
    }
    .environment(\.defaultMinListRowHeight, 0)
    .font(.base)
    .listSectionSpacing(.custom(16))
    // 16 pt side margins on every phone; iOS's own are
    // 20 from about 400 pt wide.
    .contentMargins(.horizontal, 16, for: .scrollContent)
    .scrollContentBackground(.hidden)
    .background(Theme.background)
  }
}

extension View {
  /// A row drawn on its own, without a card: a button or control that is
  /// its own card (Add food, the Day/Week/Month control).
  func bareRow() -> some View {
    listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
  }

  /// A row's padding (`py` is usually 12): 16 at the sides and 2 more above
  /// and below for a taller line (24 for 16 pt text; iOS's is about 19).
  func rowPadding(_ py: CGFloat, px: CGFloat = 16) -> some View {
    rowPadding(top: py, bottom: py, px: px)
  }

  func rowPadding(top: CGFloat, bottom: CGFloat, px: CGFloat = 16) -> some View {
    listRowInsets(EdgeInsets(top: top + 2, leading: px, bottom: bottom + 2, trailing: px))
  }

  /// A row whose content changes height on a tap inside it (Substances and
  /// sleep's chips, 2026-11-18): the List animates the row's height while
  /// the content is already its new size, and a row centres it, so the
  /// tapped chip slid up or down and back. Held at the top, it stays put.
  func pinnedToRowTop() -> some View {
    frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  /// A card tinted with the accent at 10 % (the deload check, the readiness
  /// note), padded 16 × 12.
  func accentCard() -> some View {
    modifier(AccentCard())
  }

  /// A tab's title (30 pt bold, tight).
  func titleLine() -> some View {
    modifier(TitleLine())
  }

  /// A card outside a List (Theme.surface).
  func cardBackground(radius: CGFloat = Theme.cardRadius) -> some View {
    background(Theme.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
  }

  /// A chip, field or track inside a card (`Theme`'s background colour).
  func chipBackground(radius: CGFloat) -> some View {
    background(Theme.background, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
  }

  /// The inline navigation title every sheet and pushed form uses.
  /// Under it the first card starts after the cards' own 16 pt gap: iOS's
  /// list left about 45 pt (your find, 2026-11-11: the black space at
  /// the top of a meal). `Theme.background` fills the whole screen, under
  /// the bar too: a screen that isn't one `CardList` (Photos' grid) showed
  /// iOS's white above its own background (your find, 2026-11-24).
  func inlineTitle(_ title: String) -> some View {
    navigationTitle(title).navigationBarTitleDisplayMode(.inline)
      .contentMargins(.top, InlineTitleMetrics.firstCardGap, for: .scrollContent)
      .containerBackground(Theme.background, for: .navigation)
  }

  /// The Cancel (left) and confirm (right) buttons of a sheet or form.
  func sheetButtons(cancel: SheetButton? = nil, confirm: SheetButton? = nil) -> some View {
    toolbar {
      if let cancel {
        ToolbarItem(placement: .cancellationAction) { Button(cancel.label, action: cancel.action) }
      }
      if let confirm {
        ToolbarItem(placement: .confirmationAction) { Button(confirm.label, action: confirm.action).disabled(confirm.disabled) }
      }
    }
  }

  /// Asks before an edit that changes what past logs say (a food's label,
  /// a product's strength): `save` is set by the form's Save when its
  /// edit does, and gets the answer (true: past logs too).
  func pastLogsQuestion(_ save: Binding<PastLogsSave?>) -> some View {
    confirmationDialog(
      "Change past logs of this entry too?",
      isPresented: Binding(get: { save.wrappedValue != nil }, set: { if !$0 { save.wrappedValue = nil } }),
      titleVisibility: .visible, presenting: save.wrappedValue
    ) { pending in
      Button("Change past logs too") { pending.run(true) }
      Button("Only new logs") { pending.run(false) }
      Button("Cancel", role: .cancel) {}
    }
  }

  /// Just "Close" on the left.
  func closeButton(_ action: @escaping () -> Void) -> some View {
    sheetButtons(cancel: SheetButton("Close", action: action))
  }
}

/// A section's heading (14 pt, medium, muted) over its card.
struct CardHeader<Content: View>: View {
  @ViewBuilder let content: Content
  var body: some View {
    content.font(.sm.weight(.medium)).foregroundStyle(.secondary).textCase(nil)
  }
}

/// A group's title above its cards (18 pt semibold, 4 pt in from the
/// cards' edge, 8 pt above them), with something
/// on its right (Edit, today's line). Use it as a section's header: a row
/// is clipped to its card's rounded corners even when the card is clear.
struct SectionTitle<Trailing: View>: View {
  let title: String
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      // Color(.label): a header dims `.primary` to grey.
      Text(title).font(.lg.weight(.semibold)).foregroundStyle(Color(uiColor: .label))
      Spacer()
      trailing
    }
    .textCase(nil)
    // A header sits 16 pt in from the card's edge and about 14 pt above it.
    .padding(.horizontal, -12)
    .padding(.bottom, -6)
  }
}

/// A note under a card (12 pt muted text).
struct CardFooter<Content: View>: View {
  @ViewBuilder let content: Content
  var body: some View {
    content.font(.xs).foregroundStyle(.secondary)
  }
}

extension Section where Parent == CardHeader<Text>, Footer == EmptyView, Content: View {
  /// A section with a plain heading (`CardHeader`).
  init(heading: String, @ViewBuilder content: () -> Content) {
    self.init(content: content, header: { CardHeader { Text(heading) } })
  }
}

/// Specimen's text sizes (named like Tailwind's text-xs … text-4xl), fixed:
/// Specimen doesn't follow the iPhone's Text Size (RootView pins it), so a
/// label is always the size set here. Text without a size is `.base`.
extension Font {
  /// 11, the smallest labels (the ring's "/ 2 500 kcal")
  static let tiny = Font.system(size: 11)
  /// text-xs, 12
  static let xs = Font.system(size: 12)
  /// text-sm, 14
  static let sm = Font.system(size: 14)
  /// text-base, 16 (the default)
  static let base = Font.system(size: 16)
  /// text-lg, 18
  static let lg = Font.system(size: 18)
  /// text-xl, 20
  static let xl = Font.system(size: 20)
  /// text-2xl, 24
  static let xl2 = Font.system(size: 24)
  /// text-3xl, 30
  static let xl3 = Font.system(size: 30)
  /// text-4xl, 36
  static let xl4 = Font.system(size: 36)
}

/// The save waiting on `pastLogsQuestion`'s answer.
struct PastLogsSave {
  let run: (_ fixPast: Bool) -> Void

  /// Saves at once (past logs too) unless the edit changes past logs
  /// (`asks`); then it waits for the answer.
  static func ask(if asks: Bool, _ pending: Binding<PastLogsSave?>, _ save: @escaping (_ fixPast: Bool) -> Void) {
    if asks { pending.wrappedValue = PastLogsSave(run: save) } else { save(true) }
  }
}

struct SheetButton {
  let label: String
  var disabled = false
  let action: () -> Void

  init(_ label: String, disabled: Bool = false, action: @escaping () -> Void) {
    self.label = label
    self.disabled = disabled
    self.action = action
  }
}

/// A small sheet: a navigation stack with an inline title and its buttons,
/// optionally at the medium detent.
struct SheetScaffold<Content: View>: View {
  let title: String
  var cancel: SheetButton?
  var confirm: SheetButton?
  var medium = false
  @ViewBuilder let content: Content

  var body: some View {
    let stack = NavigationStack {
      content.inlineTitle(title).sheetButtons(cancel: cancel, confirm: confirm)
    }
    if medium { stack.presentationDetents([.medium]) } else { stack }
  }
}

/// A form row: the label, then a right-aligned decimal field. An hours
/// field with its unit is `HoursFieldRow` (LateWithinViews.swift).
struct DecimalFieldRow: View {
  let title: String
  @Binding var text: String
  var placeholder = "–"
  let width: CGFloat

  var body: some View {
    HStack {
      Text(title)
      Spacer()
      TextField(placeholder, text: $text)
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: width)
        .monospacedDigit()
    }
  }
}

/// Under a pasted label box that is the item's contents (supplements,
/// calorie-free caffeine): the lines left to fix, named; Save waits for them.
struct LabelLinesNote: View {
  /// Every line left to fix (Micros.parseMicroText `skipped`).
  let skipped: [String]
  /// Those that list a nutrient twice.
  let twice: [String]

  var body: some View {
    let unread = skipped.filter { !twice.contains($0) }
    if !unread.isEmpty {
      Text("Couldn't read: \(unread.joined(separator: ", ")) — fix or remove to save.").font(.sm).foregroundStyle(.red)
    }
    if !twice.isEmpty {
      Text("Listed twice: \(twice.joined(separator: ", ")) — keep one to save.").font(.sm).foregroundStyle(.red)
    }
  }
}

private struct AccentCard: ViewModifier {
  @Environment(\.accent) private var accent
  func body(content: Content) -> some View {
    content.listRowBackground(Theme.surface.overlay(accent.opacity(0.1))).rowPadding(12)
  }
}

private struct TitleLine: ViewModifier {
  func body(content: Content) -> some View {
    content.font(.xl3.bold()).tracking(-0.75).accessibilityAddTraits(.isHeader)
  }
}

/// Typing over a number field's amount replaces it, without deleting it
/// first (your rule, 2026-11-11), and without painting it: a tap puts the
/// caret at the end and greys the amount, as a placeholder looks; the first
/// digit typed replaces it (back in full colour), the first ⌫ clears it.
/// Leaving without typing keeps the amount. A blue select-all with its
/// Cut/Copy menu looked heavy (2026-11-11). After the caret is moved into the
/// number, typing edits it in place. 2 s after the last key the keyboard goes
/// (your choice, 2026-11-11); Done still closes it at once. One observer for
/// every number field (grams, label values, weight, blood pressure, height,
/// half-life). The grey is the field's alpha: SwiftUI sets its text colour
/// back, not its alpha.
enum NumberFields {
  /// The field whose amount the next keystroke replaces, and that amount.
  @MainActor private static var armed: (field: UITextField, text: String)?
  /// Closes the keyboard once typing has paused.
  @MainActor private static var hide: Task<Void, Never>?

  /// How grey a replaceable amount is (about a placeholder's).
  static let armedAlpha: CGFloat = 0.4
  /// The pause after the last key before the keyboard goes.
  static let hideAfter: Duration = .seconds(2)

  @MainActor static func replaceOnFirstKey() {
    observe(UITextField.textDidBeginEditingNotification) { begin($0) }
    observe(UITextField.textDidChangeNotification) { changed($0) }
    observe(UITextField.textDidEndEditingNotification) { ended($0) }
  }

  @MainActor private static func observe(_ name: Notification.Name, _ act: @escaping @MainActor (UITextField) -> Void) {
    NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
      // Posted on the main queue (queue: .main), where the field lives.
      nonisolated(unsafe) let object = note.object
      MainActor.assumeIsolated {
        guard let field = object as? UITextField, [.decimalPad, .numberPad].contains(field.keyboardType) else { return }
        act(field)
      }
    }
  }

  @MainActor private static func begin(_ field: UITextField) {
    disarm()
    hide?.cancel()
    guard let text = field.text, !text.isEmpty else { return }
    armed = (field, text)
    field.alpha = armedAlpha
    // UIKit puts the caret where the finger landed, so the move waits a turn.
    DispatchQueue.main.async {
      guard armed?.field === field else { return }
      field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
    }
  }

  @MainActor private static func ended(_ field: UITextField) {
    if armed?.field === field { disarm() }
    hide?.cancel()
  }

  @MainActor private static func disarm() {
    armed?.field.alpha = 1
    armed = nil
  }

  /// Typed at the end: only what was typed stays. Deleted from the end: all
  /// of it goes. Anything else (the caret was moved): edited in place.
  @MainActor private static func changed(_ field: UITextField) {
    hide?.cancel()
    hide = Task { @MainActor [weak field] in
      try? await Task.sleep(for: hideAfter)
      guard !Task.isCancelled, let field, field.isFirstResponder else { return }
      field.resignFirstResponder()
    }
    guard let old = armed?.text, armed?.field === field else { return }
    disarm()
    let new = field.text ?? ""
    let oldLength = (old as NSString).length
    if new.count > old.count, new.hasPrefix(old), let cut = field.position(from: field.beginningOfDocument, offset: oldLength) {
      field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: cut)
    } else if new.count < old.count, old.hasPrefix(new), !new.isEmpty {
      field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
    } else {
      return
    }
    // As the keyboard's ⌫, so SwiftUI's binding hears it.
    field.deleteBackward()
    field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
  }
}
