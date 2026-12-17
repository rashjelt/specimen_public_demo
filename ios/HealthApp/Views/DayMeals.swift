// Food's day (FoodView.swift): the logged meals, closed until tapped, and
// the first and last meal time in 30 min steps.
import HealthCore
import HealthData
import SwiftUI

/// The day's logged meals, latest eaten first, closed until tapped.
struct DayMeals: View {
  let home: FoodHome
  let entries: [LoggedEntry]
  let onOpen: (LoggedEntry) -> Void
  @State private var open = false

  /// The meals that get ✓P: meals within an hour of each other count as one (batch D).
  private var proteinMet: Set<String> {
    guard let kg = home.trendKg else { return [] }
    let meals = entries.filter { !$0.isNonMeal }
    let met = Insights.proteinMet(
      meals.map { (atMs: $0.eatenAt.flatMap(parseMs), protein: $0.macros.protein) },
      thresholdG: Nutrition.proteinMealThreshold(kg))
    return Set(met.map { meals[$0].id })
  }

  var body: some View {
    if !entries.isEmpty {
      Section {
        Button {
          Motion.toggle($open)
        } label: {
          HStack {
            Text("Meals").fontWeight(.medium)
            Spacer()
            Text("\(entries.count) logged").font(.sm).foregroundStyle(.secondary)
            Chevron(open: open)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowPadding(16)
        if open {
          ForEach(Nutrition.byTimeEaten(entries, eatenAt: \.eatenAt, createdAt: \.createdAt)) { e in
            Button {
              onOpen(e)
            } label: {
              MealRow(home: home, entry: e, proteinMet: proteinMet.contains(e.id))
            }
            .buttonStyle(.plain)
          }
        }
      }
    }
  }
}

struct MealRow: View {
  let home: FoodHome
  let entry: LoggedEntry
  /// Its feeding reaches 0.4 g/kg (DayMeals.proteinMet).
  let proteinMet: Bool

  var body: some View {
    let m = entry.macros
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(entry.name).fontWeight(.medium).lineLimit(1)
          if home.showMicrosMissing, entry.items.contains(where: { !$0.microsCovered }) { MicrosMissing() }
          if let tag = entry.nonMealTag { Text("(\(tag))").font(.xs).foregroundStyle(.secondary) }
        }
        HStack(spacing: 4) {
          Text(Nutrition.macroLine(m))
          if proteinMet {
            Text("✓P").foregroundStyle(Color.protein).accessibilityLabel("At least \(Format.kg(Nutrition.proteinPerMealGPerKg)) g/kg protein in this meal or with meals within an hour")
          }
          Text(
            entry.items.count > 1
              ? "\(entry.items.count) ingredients"
              : "\(Format.metric(entry.items.first?.grams)) \(entry.items.first?.unit ?? "g")")
        }
        .font(.sm)
        .foregroundStyle(.secondary)
        .monospacedDigit()
      }
      Spacer()
      if let at = entry.eatenAt.flatMap(Timestamp.parse) {
        Text(Format.clock(at)).font(.sm).foregroundStyle(.secondary).monospacedDigit()
      }
      ScreenChevron()
    }
    .contentShape(Rectangle())
  }
}

/// First and last meal time in 30 min steps; one meal has no window.
struct MealTimes: View {
  let session: UserSession
  let entries: [LoggedEntry]
  /// A night out is on for this day: its meal times run past 04:00.
  var openEnd = false
  let onError: (String) -> Void

  var body: some View {
    if !entries.isEmpty {
      let timed = entries.compactMap { e in e.eatenAt.flatMap { FoodDay.foodDayMinutes($0, day: e.day) }.map { (e, $0) } }
        .sorted { $0.1 < $1.1 }
      Section {
        if timed.isEmpty {
          Text("No meal times — this day was logged afterwards.").font(.sm).foregroundStyle(.secondary)
        } else if timed.count == 1 {
          HStack {
            MealStepper(label: "Meal time", entry: timed[0].0, shift: shift)
            Spacer()
            VStack(spacing: 4) {
              Text("Today so far").font(.xs).foregroundStyle(.secondary)
              Text("One meal").font(.sm.weight(.semibold))
            }
          }
        } else {
          // No gaps beside the spacers, so
          // the window fits between the steppers on a 375 pt phone.
          HStack(spacing: 0) {
            MealStepper(label: "First meal", entry: timed[0].0, shift: shift)
            Spacer(minLength: 4)
            VStack(spacing: 4) {
              Text("Window").font(.xs).foregroundStyle(.secondary).fixedSize()
              Text(Format.hoursMinutes(timed[timed.count - 1].1 - timed[0].1)).font(.sm.weight(.semibold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
            }
            Spacer(minLength: 4)
            MealStepper(label: "Last meal", entry: timed[timed.count - 1].0, shift: shift)
          }
          .rowPadding(12, px: 12)
        }
      }
    }
  }

  private func shift(_ e: LoggedEntry, _ delta: Double) {
    guard let iso = e.eatenAt, let at = Timestamp.parse(iso) else { return }
    let ms = at.timeIntervalSince1970 * 1000
    let next = FoodDay.shiftMealTime(ms: ms, deltaMin: delta, foodDay: e.day, openEnd: openEnd)
    if next == ms { return }
    do {
      try session.write { try $0.setEatenAt(id: e.id, eatenAt: Timestamp.iso(Date(timeIntervalSince1970: next / 1000))) }
    } catch {
      onError("Couldn't change the time on this phone: \(error)")
    }
  }
}

struct MealStepper: View {
  let label: String
  let entry: LoggedEntry
  let shift: (LoggedEntry, Double) -> Void

  var body: some View {
    VStack(spacing: 2) {
      Text(label).font(.xs).foregroundStyle(.secondary)
      HStack(spacing: 4) {
        Button("−") { shift(entry, -30) }.accessibilityLabel("\(label) 30 min earlier")
        Text(entry.eatenAt.flatMap(Timestamp.parse).map { Format.clock($0) } ?? "—")
          .font(.lg.weight(.semibold))
          .monospacedDigit()
          .fixedSize()
          .frame(minWidth: 56)
        Button("+") { shift(entry, 30) }.accessibilityLabel("\(label) 30 min later")
      }
      .buttonStyle(.round)
    }
  }
}
