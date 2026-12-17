// Substances: one-tap buttons, the moon opening NightOutSheet.swift, End and
// Delete on Night Out, the Taken list and the Undo bar. While a night is on,
// the tab is "Night Out" and everything lands on the night's day.
// Supplements: SupplementViews.swift; sections: SubstanceSections.swift.
import HealthCore
import HealthData
import SwiftUI

/// What a Substances sheet shows.
enum SubstanceSheet: Identifiable {
  /// The Night out sheet (the moon on the title line).
  case nightOut
  case drink
  case mg(product: IntakeProduct, at: Double)
  case retime(SubstanceLogRow)
  case supplement(SupplementRoute)
  /// A caffeine, nicotine or drink item's form (Edit mode, or hold it).
  case item(SubstanceEdit)
  var id: String {
    switch self {
    case .nightOut: "nightOut"
    case .drink: "drink"
    case .mg(let p, _): "mg:\(p.id)"
    case .retime(let r): "retime:\(r.id)"
    case .supplement(let r): "supplement:\(r.hashValue)"
    case .item(let e): "item:\(e.id)"
    }
  }
}

struct SubstancesView: View {
  let session: UserSession
  /// The tab bar's observation (it needs the Night Out title anyway), so
  /// the tab draws with it at once instead of waiting for a read of its own.
  let home: SubstancesHome?
  // Internal, not private: SubstanceSections.swift's sections use them.
  @State var now = Date()
  @State var sheet: SubstanceSheet?
  @State private var error: String?
  @State private var undo: UndoOffer?
  @State private var showLibrary = false
  @State var confirmDelete = false
  @State private var logOpen = true
  /// Recent nights' screen, pushed from the Night out sheet's row.
  @State private var showRecent = false
  /// Edit mode (2026-11-19): "+ Add", × and edit on every item, the Order card.
  @State var editing = false
  @State var deleting: Deleting?
  /// The day screen's sections in your order (SubstancesLayout), on this phone.
  @AppStorage("substances.order") private var orderText = ""

  /// A caffeine, nicotine or drink item about to go to Library's Deleted.
  struct Deleting {
    let kind: String
    let id: String
    let name: String
  }
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dayMarks) private var marks

  private let tick = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

  var body: some View {
    let on = home?.isOn(now: now) ?? false
    TabScreen(title: on ? "Night Out" : "Substances", session: session) {
      // Edit on the day screen only: a night out is no time to rearrange.
      // Edit lives in ⋯; while editing, Done stays on the title line, the
      // one way out of it.
      if editing && !on {
        Button("Done") { withAnimation(Motion.change) { editing = false } }
          .buttonStyle(.pill)
      }
      // Night out beside ⋯, same size and accent (the user's pick 2026-12-15).
      if !editing && !on && home?.settings.nightOut == true {
        Button { sheet = .nightOut } label: {
          Image(systemName: "moon.stars").font(.xl2).foregroundStyle(.tint)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Night out")
      }
      MoreMenu {
        if !on && !editing {
          Button("Edit", systemImage: "pencil") { withAnimation(Motion.change) { editing = true } }
        }
        Button("Library", systemImage: "books.vertical") { showLibrary = true }
        if let home { DayMarkMenuItem(day: home.today(now: now), fromSubstances: true) }
      }
      .navigationDestination(isPresented: $showLibrary) { SubstanceLibraryView(session: session) }
      .navigationDestination(isPresented: $showRecent) {
        if let home { RecentNightsView(session: session, first: home) }
      }
    } content: {
      if let home { content(home, on: on) }
    }
    .overlay(alignment: .bottom) { UndoBar(offer: $undo) }
    .onReceive(tick) { now = $0 }
    // The tick waits up to 15 s after a return: until then the lines were
    // the last visit's (yesterday's caffeine as "Today 200 mg, mostly cleared").
    .onChange(of: scenePhase) { _, phase in if phase == .active { now = Date() } }
    .onChange(of: on) { _, now in if now { editing = false } }
    .sheet(item: $sheet) { s in
      if let home { sheetView(s, home) }
    }
    .confirmationDialog(
      deleting.map { "Delete \($0.name)?" } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
      titleVisibility: .visible, presenting: deleting
    ) { d in
      Button("Delete", role: .destructive) { write { try $0.deleteSubstance(kind: d.kind, id: d.id) } }
    } message: { _ in
      Text(
        "It moves to Deleted at the bottom of Library: restore it there within \(SubstanceLibraryView.keepDeletedDays) days, then it's gone for good. Past logs stay saved."
      )
    }
  }

  @ViewBuilder private func content(_ home: SubstancesHome, on: Bool) -> some View {
    let from = home.from(now: now)
    let foods = home.foodLogs.map(\.foodLog)
    let intake = home.intakeLogs.map(\.log)
    let alcohol = Exposures.alcoholIn(foods, from: from, to: .infinity)
    let s = home.settings
    if marks.mark(on: home.today(now: now))?.substances == true {
      Section { DayMarkNotLogged(session: session, day: home.today(now: now), food: false) { error = $0 } }
    }
    if on, let night = home.night {
      Section {
        Text(nightLine(night, alcohol))
          .font(.sm)
          .foregroundStyle(.secondary)
          .monospacedDigit()
          .padding(.horizontal, 4)
          .bareRow()
      }
    }
    if let error { Section { Text(error).foregroundStyle(.red) } }
    if !on {
      // The day screen: each part in your order (Edit's Order card).
      let shown = daySections(s)
      if editing {
        OrderCard(shown: shown) { from, to in
          orderText = SubstancesLayout.text(
            SubstancesLayout.moved(SubstancesLayout.order(orderText), shown: shown.map(\.key), from: from, to: to))
        }
      }
      ForEach(shown.map(\.key), id: \.self) { key in
        daySection(key, home, foods: foods, intake: intake, alcohol: alcohol, from: from)
      }
    } else {
      Section {
        VStack(spacing: 4) {
          Text(Format.drinksText(alcohol.drinks)).font(.xl3.weight(.bold))
          Text("\(Format.num(alcohol.grams, 0)) g alcohol = \(Format.num(alcohol.standardDrinks, 1)) standard drinks")
            .font(.sm)
            .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .rowPadding(16)
      }
      alcoholSection(home, alcohol, on: on, from: from)
      if s.nicotine { nicotineSection(home, intake, on: on, from: from) }
      if s.caffeine { caffeineSection(home, foods, intake, on: on, from: from) }
      // As needed on the night's own screen (it was only behind the
      // Supplements row, 2026-11-16).
      if s.supplements {
        SupplementSections(
          home: home, now: now, open: { sheet = .supplement($0) }, takeAsNeeded: { take($0, home) },
          write: tapWrite, parts: ["asNeeded"])
      }
      logList(home, from: from, on: on)
    }
    if on, let night = home.night {
      Section {
        Button("End night", role: .destructive) { write { try $0.endNight(id: night.row.id) } }
          .frame(maxWidth: .infinity)
          .fontWeight(.semibold)
          .rowPadding(14)
        Button("Started by mistake? Delete night out") { confirmDelete = true }
          .frame(maxWidth: .infinity)
          .font(.sm)
          .foregroundStyle(.secondary)
          .confirmationDialog("Delete this night out? Past logs stay saved.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete night out", role: .destructive) { write { try $0.deleteNight(id: night.row.id) } }
          }
        if s.supplements {
          Button {
            sheet = .supplement(.lists)
          } label: {
            HStack {
              Text("Supplements").fontWeight(.medium)
              Spacer()
              Text(s.dailyList ? "Daily" : "AM, PM").font(.sm).foregroundStyle(.secondary)
              ScreenChevron()
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .rowPadding(14)
        }
      }
    }
  }

  /// The day screen's parts, in your order (`SubstancesLayout.defaults`
  /// until you drag one); those switched off in Settings left out.
  private func daySections(_ s: SubstanceSettings) -> [(key: String, name: String)] {
    let names = [
      "am": s.dailyList ? "Daily" : "AM", "pm": "PM", "asNeeded": "As needed", "caffeine": "Caffeine",
      "nicotine": "Nicotine", "alcohol": "Alcohol", "taken": "Taken today", "schedule": "View supplement schedule",
    ]
    let shown = [
      "am": s.supplements, "pm": s.supplements && !s.dailyList, "asNeeded": s.supplements, "caffeine": s.caffeine,
      "nicotine": s.nicotine, "alcohol": s.alcoholOnSubstances, "taken": true, "schedule": s.supplements,
    ]
    return SubstancesLayout.order(orderText).filter { shown[$0] == true }.map { ($0, names[$0] ?? $0) }
  }

  @ViewBuilder private func daySection(
    _ key: String, _ home: SubstancesHome, foods: [FoodLog], intake: [IntakeLog], alcohol: AlcoholSummary, from: Double
  ) -> some View {
    switch key {
    case "am", "pm", "asNeeded":
      SupplementSections(
        home: home, now: now, open: { sheet = .supplement($0) }, takeAsNeeded: { take($0, home) },
        write: tapWrite, parts: [key], editing: editing)
    case "caffeine": caffeineSection(home, foods, intake, on: false, from: from)
    case "nicotine": nicotineSection(home, intake, on: false, from: from)
    case "alcohol": alcoholSection(home, alcohol, on: false, from: from)
    case "taken": logList(home, from: from, on: false)
    case "schedule":
      // A card of its own opening its screen: opened in place it was over
      // a page (own screens step 4, SupplementScheduleView.swift).
      Section {
        InsightLink(title: "View supplement schedule", value: nil) {
          SupplementScheduleView(session: session, first: home)
        }
      }
    default: EmptyView()
    }
  }

  @ViewBuilder private func logList(_ home: SubstancesHome, from: Double, on: Bool) -> some View {
    let rows = home.rows(from: from)
    if !rows.isEmpty {
      // A closable card (your request, 2026-11-16), open each time the tab opens.
      Section {
        OpenCloseTitle(title: on ? "Taken tonight" : "Taken today", open: $logOpen)
        if logOpen {
          logRows(rows)
        }
      }
    }
  }

  private func logRows(_ rows: [SubstanceLogRow]) -> some View {
    ForEach(rows) { r in
      HStack {
        Button {
          sheet = .retime(r)
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
              Text(r.name).fontWeight(.medium).foregroundStyle(.primary)
            }
            Text("\(Format.clock(Timestamp.parse(r.at)!))\(r.detail.isEmpty ? "" : ", \(r.detail)")")
              .font(.sm)
              .foregroundStyle(.secondary)
              .monospacedDigit()
          }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Change the time")
        Spacer()
        Button {
          write { try $0.removeLog(kind: r.kind, id: r.id) }
          if undo?.id == r.id { undo = nil }
        } label: {
          Image(systemName: "xmark").font(.xs.weight(.semibold))
        }
        .buttonStyle(.round)
        .accessibilityLabel("Remove \(r.name)")
      }
      .rowPadding(10)
    }
  }

  /// The Undo bar's offer for a log just made; Undo removes it (a failure
  /// keeps the bar, with the red line).
  private func offerUndo(_ kind: SubstanceLogRow.Kind, _ id: String, _ name: String) {
    undo = UndoOffer(id: id, text: "\(name) logged") { write { try $0.removeLog(kind: kind, id: id) } != nil }
  }

  @ViewBuilder private func sheetView(_ s: SubstanceSheet, _ home: SubstancesHome) -> some View {
    switch s {
    case .nightOut:
      NightOutSheet(session: session, home: home, now: now, close: { sheet = nil }) {
        // The sheet goes down as the screen slides in (the user's 2a).
        sheet = nil
        showRecent = true
      }
    case .drink:
      NavigationStack {
        SubstanceFoodForm(session: session, food: nil, substance: "alcohol") { sheet = nil }
      }
    case .mg(let p, let at):
      WithDayMarks(session: session) { marks in
        MgSheet(product: p) { mg in
          marks.ask(day: home.dayOf(at, now: Date()), .intake) {
            log(product: p, at: at, dose: mg)
            sheet = nil
          }
        } onClose: { sheet = nil }
      }
    case .supplement(let route):
      SupplementFlow(session: session, first: home, route: route) { sheet = nil }
    case .item(let e):
      NavigationStack {
        switch e {
        case .food(let substance, let f): SubstanceFoodForm(session: session, food: f, substance: substance) { sheet = nil }
        case .product(let substance, let p): IntakeProductForm(session: session, product: p, substance: substance) { sheet = nil }
        // Supplements open through SupplementFlow.
        case .supplement: EmptyView()
        }
      }
    case .retime(let r):
      let n = epochMs(Date())
      TimeSheet(
        title: r.name, min: home.from(now: Date()), max: n + Intake.caffeineDelayMin * 60_000,
        defaultMs: parseMs(r.at) ?? n
      ) { t in
        let iso = isoString(ms: t)
        write { try $0.setLogTime(kind: r.kind, id: r.id, at: iso, day: home.dayOf(t, now: Date())) }
        sheet = nil
      } onClose: { sheet = nil }
    }
  }

  // MARK: Logging

  /// A caffeine tap counts 30 min later (you tap, then drink).
  private func tapTime(caffeine: Bool, _ home: SubstancesHome) -> Double {
    let n = Date()
    let t = epochMs(n)
    return caffeine ? Intake.caffeineLogTime(tapMs: t) { home.dayOf($0, now: n) } : t
  }

  func tap(food f: FoodItem, _ home: SubstancesHome) {
    let at = tapTime(caffeine: f.substance == "caffeine", home)
    marks.ask(day: home.dayOf(at, now: Date()), .foodEntry(substances: [f.substance])) {
      let id = write { try $0.logExact(food: f, at: isoString(ms: at), day: home.dayOf(at, now: Date())) }
      if let id { offerUndo(.food, id, f.name) }
    }
  }

  func tap(product p: IntakeProduct, _ home: SubstancesHome) {
    let at = tapTime(caffeine: p.substance == "caffeine", home)
    if p.unit == Intake.mgUnit {
      // Asked inside the mg sheet, on its Log (`WithDayMarks`).
      sheet = .mg(product: p, at: at)
    } else {
      marks.ask(day: home.dayOf(at, now: Date()), .intake) { log(product: p, at: at, dose: nil) }
    }
  }

  /// As needed: one more dose now; the Undo bar takes it back.
  private func take(_ s: Supplement, _ home: SubstancesHome) {
    let n = Date()
    if let p = s.product {
      log(product: p, at: epochMs(n), dose: nil)
    } else if let f = s.food {
      let id = write { try $0.logExact(food: f, at: isoString(ms: epochMs(n)), day: home.dayOf(epochMs(n), now: n)) }
      if let id { offerUndo(.food, id, f.name) }
    }
  }

  private func log(product p: IntakeProduct, at: Double, dose: Double?) {
    let id = write { try $0.logIntake(product: p, at: isoString(ms: at), dose: dose) }
    if let id { offerUndo(.intake, id, p.name) }
  }

  private func tapWrite(_ change: @escaping @Sendable (LocalDatabase) throws -> Void) async -> Bool {
    error = await session.saveOffMain(change)
    return error == nil
  }

  @discardableResult
  func write<T>(_ change: (LocalDatabase) throws -> T) -> T? {
    let saved = session.save(change)
    error = saved.error
    return saved.value
  }

  private func nightLine(_ night: NightInfo, _ alcohol: AlcoholSummary) -> String {
    let since = "Since \(Format.clock(Timestamp.parse(night.row.startedAt)!))"
    guard let last = alcohol.lastAt.flatMap(parseMs) else { return since }
    return "\(since), last drink \(Format.hoursMinutes((epochMs(now) - last) / 60_000)) ago"
  }
}
