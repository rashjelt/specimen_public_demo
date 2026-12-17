// The meal composer's parts (FoodComposer.swift): the meal's time (a row,
// and the glass capsule beside Log), the day after this meal, and the
// ingredient search.
import HealthCore
import HealthData
import SwiftUI

/// "Time − 18:30 +": 30 min steps within the food day.
struct MealTimeRow: View {
  let ms: Double
  let day: String
  /// A night out runs the day on past 03:30.
  var openEnd = false
  let onChange: (Double) -> Void

  var body: some View {
    HStack {
      Text("Time").foregroundStyle(.secondary)
      Spacer()
      Button("−") { onChange(FoodDay.shiftMealTime(ms: ms, deltaMin: -30, foodDay: day, openEnd: openEnd)) }
        .accessibilityLabel("30 min earlier")
      Text(Format.clock(Date(timeIntervalSince1970: ms / 1000)))
        .font(.base.weight(.semibold))
        .monospacedDigit()
        .frame(minWidth: 56)
      Button("+") { onChange(FoodDay.shiftMealTime(ms: ms, deltaMin: 30, foodDay: day, openEnd: openEnd)) }
        .accessibilityLabel("30 min later")
    }
    .buttonStyle(.round)
  }
}

/// The same in a glass capsule floating left of a meal's Log or Save.
struct MealTimeBar: View {
  let ms: Double
  let day: String
  var openEnd = false
  let onChange: (Double) -> Void
  @Environment(\.accent) private var accent

  var body: some View {
    HStack(spacing: 0) {
      Text("Time").font(.sm).foregroundStyle(.secondary).padding(.leading, 14).padding(.trailing, 2)
      step("minus", -30, "30 min earlier")
      Text(Format.clock(Date(timeIntervalSince1970: ms / 1000)))
        .font(.lg.weight(.semibold))
        .monospacedDigit()
        .frame(minWidth: 54)
      step("plus", 30, "30 min later")
    }
    .frame(minHeight: 44)
    .glassCapsule()
  }

  private func step(_ symbol: String, _ delta: Double, _ label: String) -> some View {
    Button {
      onChange(FoodDay.shiftMealTime(ms: ms, deltaMin: delta, foodDay: day, openEnd: openEnd))
    } label: {
      Image(systemName: symbol).font(.base.weight(.semibold)).foregroundStyle(accent).frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

/// The day with this meal added: calories against the day's goal (a
/// suggestion's: the goal by bedtime) and protein against its target.
struct AfterMeal: View {
  @Environment(\.accent) private var accent
  let home: FoodHome
  let spec: ComposeSpec
  let meal: Macros

  var body: some View {
    let (day, oldId, pick): (String?, String?, SuggestPick?) = {
      switch spec.mode {
      case .log(let d, _): return (d, nil, nil)
      case .entry(let id): return (home.entries.first(where: { $0.id == id })?.day, id, nil)
      case .savedMeal: return (nil, nil, nil)
      case .suggestion(let p): return (home.today, nil, p)
      }
    }()
    if let day {
      // Editing a logged meal: the day without its old version.
      let old = oldId.flatMap { id in home.entries.first { $0.id == id } }?.macros ?? .zero
      let totals = home.days[day]?.totals ?? .zero
      let kcalGoal = pick?.goalByBedtime ?? home.goal.total(day)
      let proteinGoal = home.targets.dailyProteinG.map(Double.init).flatMap { $0 > 0 ? $0 : nil }
      if kcalGoal != nil || proteinGoal != nil {
        VStack(alignment: .leading, spacing: 6) {
          Divider().padding(.top, 6).padding(.bottom, 4)
          Group {
            if let pick, pick.expected > 0 {
              Text("\(day == home.today ? "Today" : Format.dayLabel(day)) after this (goal by bedtime, incl. ~\(Format.metric(pick.expected)) kcal activity)")
            } else {
              Text("\(day == home.today ? "Today" : Format.dayLabel(day)) after this")
            }
          }
          .font(.xs)
          .foregroundStyle(.secondary)
          if let goal = kcalGoal {
            let left = goal - (totals.kcal - old.kcal) - meal.kcal
            AfterRow(
              name: "Calories", eaten: totals.kcal - old.kcal, meal: meal.kcal, goal: goal, color: accent,
              text: left < 0 ? "\(Format.metric(-left)) kcal over" : "\(Format.metric(left)) kcal left", over: left < 0)
          }
          if let goal = proteinGoal {
            let left = goal - (totals.protein - old.protein) - meal.protein
            AfterRow(
              name: "Protein", eaten: totals.protein - old.protein, meal: meal.protein, goal: goal, color: .protein,
              text: left > 0 ? "\(Format.metric(left)) g to go" : "target met ✓")
          }
        }
      }
    }
  }
}

/// "Calories ▮▮▯ 420 kcal left": eaten so far pale, this meal solid.
struct AfterRow: View {
  let name: String
  let eaten: Double
  let meal: Double
  let goal: Double
  let color: Color
  let text: String
  var over = false

  var body: some View {
    HStack(spacing: 12) {
      Text(name).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
      GeometryReader { g in
        let eatenW = min(1, max(0, eaten / goal))
        let mealW = min(1 - eatenW, max(0, meal / goal))
        HStack(spacing: 0) {
          Rectangle().fill(color.opacity(0.35)).frame(width: g.size.width * eatenW)
          Rectangle().fill(color).frame(width: g.size.width * mealW)
          Spacer(minLength: 0)
        }
        .background(Theme.background)
        .clipShape(Capsule())
      }
      .frame(height: 8)
      Text(text)
        .fontWeight(.medium)
        .foregroundStyle(over ? Color.over : .primary)
        .frame(width: 112, alignment: .trailing)
    }
    .font(.sm)
    .monospacedDigit()
  }
}

/// Search ingredients (most used first) or make a new one.
struct IngredientPicker: View {
  let home: FoodHome
  @Binding var q: String
  /// The composer's focus, so its keyboard Done closes the search too.
  var focus: FocusState<String?>.Binding
  let onPick: (FoodItem) -> Void
  let onNew: (String) -> Void
  /// Food plan step 3: scan a product's barcode.
  let onScan: () -> Void
  let onDone: () -> Void
  /// The composer's list, to bring the first results above the keyboard.
  let scroll: ScrollViewProxy
  /// Where the list's visible part ends on screen: above the keyboard and
  /// the bar floating on it (the composer measures it).
  @Binding var visibleBottom: CGFloat
  /// The bottom edge on screen of the 2nd food row (or the last, with
  /// fewer); infinity while the list hasn't drawn it.
  @State private var targetBottom = CGFloat.infinity

  var body: some View {
    let needle = q.trimmingCharacters(in: .whitespaces)
    let list = home.foodsByUse.filter { !$0.archived && $0.names.matches(needle) }
      .prefix(40)
    let target = list.dropFirst().first?.id ?? list.last?.id
    Section {
      HStack {
        TextField("Search ingredients", text: $q).textInputAutocapitalization(.never).focused(focus, equals: Self.searchFocus)
        Button(action: onScan) {
          Image(systemName: "barcode.viewfinder").font(.xl2).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .padding(.vertical, -12)
        .accessibilityLabel("Scan a barcode")
        // A 44 pt tap area that takes no more room than the word.
        Button(action: onDone) {
          Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .padding(.vertical, -12)
      }
      // Under the search, not after up to 40 ingredients, where it was out
      // of sight (your find, 2026-11-12).
      Button("+ New ingredient\(needle.isEmpty ? "" : " “\(needle)”")") { onNew(needle) }.fontWeight(.medium)
      ForEach(Array(list)) { f in
        Button {
          onPick(f)
        } label: {
          FoodLine(home: home, food: f).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: {
          if f.id == target { targetBottom = $0 }
        }
        .onDisappear { if f.id == target { targetBottom = .infinity } }
      }
    }
    // Starting a search: at least 2 foods in view above the keyboard, unless
    // they already are (your ask, 2026-11-24). Measured once the keyboard is
    // up: the list runs on behind it, so iOS still counts those rows as
    // visible (onScrollVisibilityChange said so). Typing doesn't scroll again.
    .onChange(of: focus.wrappedValue) { _, now in
      guard now == Self.searchFocus, let target else { return }
      Task {
        try? await Task.sleep(for: .milliseconds(450))
        guard targetBottom > visibleBottom + 1 else { return }
        withAnimation(Motion.change) { scroll.scrollTo(target, anchor: .bottom) }
      }
    }
  }

  /// The search field's focus key (ingredient rows use their UUIDs).
  static let searchFocus = "search"
}
