// Pieces of the ingredient form, moved out of IngredientFormView.swift
// (size), 2026-11-13: the row spacing, the number field, and the Barcode
// row (Food plan step 3) with its pop-up (the barcode audit, 2026-11-16).
import HealthCore
import HealthData
import SwiftUI

extension View {
  /// A row of the ingredient form's cards: no line under it, 8 pt
  /// between rows unless the row says otherwise.
  func formRow(top: CGFloat = 2, bottom: CGFloat = 2) -> some View {
    rowPadding(top: top, bottom: bottom).listRowSeparator(.hidden)
  }
}

extension IngredientFormView {
  /// The pop-up's title for a scanned code another ingredient has.
  static func takenTitle(_ f: FoodItem) -> String {
    if f.archived { return "Already in Deleted ingredients" }
    if f.substance == "alcohol" || f.substance == "caffeine" { return "Already on Substances" }
    return "Already in your ingredients"
  }

  /// The line under the name when another food has it.
  static func taken(_ f: FoodItem) -> String {
    let name = f.title
    if f.archived { return "Already in Deleted ingredients: \(name). Restore it in Library." }
    if f.substance == "alcohol" || f.substance == "caffeine" { return "Already on Substances: \(name)" }
    return "Already in your ingredients: \(name)"
  }

  /// Ingredient ↔ supplement; drinks and caffeine foods keep theirs.
  var canSwitch: Bool { food?.substance == nil || food?.substance == "supplement" }

  /// A field's number: nil inside when empty, nil outside when unreadable.
  func parsed(_ s: String?) -> Double?? {
    let t = (s ?? "").trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return .some(nil) }
    return Format.parseDecimal(t).map { .some($0) } ?? nil
  }

  /// A field's number (`parsed`; key as in `vals` or `ofWhich`): the one
  /// behind it while it shows what a save or a fill put there (`backs`).
  func number(_ key: String) -> Double?? {
    let t = vals[key] ?? ofWhich[key] ?? ""
    if let b = backs[key], b.unchanged(t) { return .some(b.stored) }
    return parsed(t)
  }

  /// A fill's number into its field (`vals` or `ofWhich`): shown rounded,
  /// saved as filled.
  func put(_ key: String, _ x: Double) {
    let b = ReadBack(x)
    if Micros.isOfWhich(key) { ofWhich[key] = b.text } else { vals[key] = b.text }
    backs[key] = b
  }
}

/// A small number field with its label underneath.
struct NumberField: View {
  let label: String
  let placeholder: String
  @Binding var text: String

  var body: some View {
    VStack(spacing: 4) {
      TextField(placeholder, text: $text)
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.center)
        .monospacedDigit()
        .padding(.vertical, 8)
        .chipBackground(radius: 10)
        .accessibilityLabel(label)
      Text(label).font(.tiny).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).accessibilityHidden(true)
    }
  }
}

/// The form's Barcode row: the number once scanned, saved with the food
/// also when Open Food Facts has nothing, so the next scan finds it. A scan
/// looks in the user's own ingredients first (on the phone): one of them
/// with this code is a pop-up and the code isn't kept (the barcode audit,
/// 2026-11-16); otherwise the last scan's values are taken back and the
/// product is fetched once. After any message the form stays usable by hand.
struct BarcodeRow: View {
  let session: UserSession
  /// The food being edited, which may have this barcode itself.
  let foodId: String?
  @Binding var code: String?
  /// A form opened from a meal's scan looks the code up at once.
  let lookUpAtStart: Bool
  /// Grey lines (what the fetch filled, what is missing) and the orange
  /// energy check, from the form.
  let notes: [String]
  let warning: String?
  let onProduct: (OFFProduct) -> Void
  /// A new code or ×: the last fetch's values go.
  let onTakeBack: () -> Void

  private enum Status: Equatable { case idle, loading, unreachable, notFound, noValues, failed(String) }
  @State private var status = Status.idle
  @State private var scanning = false
  /// Another ingredient with the scanned code: the pop-up's.
  @State private var other: FoodItem?
  /// The look-up at the start runs once, not again when the row comes
  /// back into view.
  @State private var started = false

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        Text(code == nil ? "Scan a barcode" : "Barcode").font(.base).foregroundStyle(.secondary)
        Spacer()
        if status == .loading { ProgressView().controlSize(.small) }
        Text(code ?? "–").font(.sm).monospacedDigit().foregroundStyle(.secondary)
        if code != nil {
          Button {
            code = nil
            status = .idle
            onTakeBack()
          } label: {
            Image(systemName: "xmark").font(.xs).frame(width: 24, height: 24).contentShape(Rectangle())
          }
          .buttonStyle(.borderless)
          .foregroundStyle(.secondary)
          .accessibilityLabel("Remove the barcode")
        }
        Button {
          scanning = true
        } label: {
          // 24 pt in a 44 pt tap area, as the meal builder's (FoodComposerParts);
          // on the frame's right, so it ends where the number boxes end.
          Image(systemName: "barcode.viewfinder").font(.xl2).frame(width: 44, height: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Scan a barcode")
      }
      message
      ForEach(notes, id: \.self) { Text($0).font(.sm).foregroundStyle(.secondary) }
      if let warning { Text(warning).font(.sm).foregroundStyle(.orange) }
    }
    .formRow()
    .sheet(isPresented: $scanning) {
      BarcodeScannerSheet(close: { scanning = false }) { look(up: $0) }
    }
    .ingredientTakenAlert($other) { f in
      do {
        try session.write { try $0.restoreSubstance(kind: "food", id: f.id) }
      } catch {
        status = .failed("Couldn't save on this phone: \(error)")
      }
    }
    .task {
      guard !started else { return }
      started = true
      if lookUpAtStart, let code { look(up: code) }
    }
  }

  @ViewBuilder private var message: some View {
    switch status {
    case .idle, .loading: EmptyView()
    case .unreachable:
      HStack(spacing: 8) {
        Text("Couldn't reach Open Food Facts.").foregroundStyle(.red)
        Button("Try again") { if let code { look(up: code) } }.buttonStyle(.borderless)
      }
      .font(.sm)
    case .notFound: Text("Not in Open Food Facts.").font(.sm).foregroundStyle(.secondary)
    case .noValues: Text("Open Food Facts has no values per 100 g for this product.").font(.sm).foregroundStyle(.secondary)
    case .failed(let text): Text(text).font(.sm).foregroundStyle(.red)
    }
  }

  /// The user's own ingredients first (an indexed lookup), then one fetch
  /// (or the one a meal's scan already started).
  private func look(up scanned: String) {
    if let found = try? session.read({ try $0.food(barcode: scanned) }), found.id != foodId {
      other = found
      return
    }
    onTakeBack()
    code = scanned
    status = .loading
    Task {
      let result: Result<OFFProduct?, Error>
      do { result = .success(try await OpenFoodFactsFetch.lookUp(scanned, userAgent: Self.userAgent)) } catch { result = .failure(error) }
      // A newer scan or a removed number: this answer is no longer asked for.
      guard code == scanned else { return }
      switch result {
      case .failure: status = .unreachable
      case .success(nil): status = .notFound
      case .success(let p?):
        status = OpenFoodFacts.labelValues(p).isEmpty && OpenFoodFacts.otherValues(p).isEmpty ? .noValues : .idle
        onProduct(p)
      }
    }
  }

  /// "Specimen/<version> (<contact>)", the contact from Secrets.xcconfig.
  static let userAgent: String = {
    let info = Bundle.main.infoDictionary ?? [:]
    return OpenFoodFacts.userAgent(
      version: info["CFBundleShortVersionString"] as? String ?? "1", contact: info["OpenFoodFactsContact"] as? String)
  }()
}

extension View {
  /// "Already in your ingredients" (or "on Substances", or "in Deleted
  /// ingredients" with Restore): the pop-up for a scanned code another
  /// ingredient has (the barcode audit, 2026-11-16, in your words: "He
  /// gets a pop-up this is already in your ingredients under name x").
  func ingredientTakenAlert(_ food: Binding<FoodItem?>, restore: @escaping (FoodItem) -> Void) -> some View {
    modifier(IngredientTakenAlert(food: food, restore: restore))
  }
}

private struct IngredientTakenAlert: ViewModifier {
  @Binding var food: FoodItem?
  let restore: (FoodItem) -> Void

  func body(content: Content) -> some View {
    content.alert(
      food.map(IngredientFormView.takenTitle) ?? "", isPresented: Binding(get: { food != nil }, set: { if !$0 { food = nil } }),
      presenting: food
    ) { f in
      if f.archived {
        Button("Restore") { restore(f) }
        Button("Cancel", role: .cancel) {}
      } else {
        Button("OK", role: .cancel) {}
      }
    } message: { f in
      Text("Under the name “\(f.title)”.")
    }
  }
}
