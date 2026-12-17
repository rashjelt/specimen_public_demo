// Food's speed fix (step 1 of the Food plan, 2026-11-13): the one-pass
// Micros.sources against the code it replaced (kept here as the
// reference), on seeded random days, so the output stays exactly the same.
import Foundation
import Testing

@testable import HealthCore

@Suite struct FoodSpeedTests {
  private static let innerSpaces = Micros.Pattern("\\s+")

  /// The replaced Micros.sources: every list rescanned for every total.
  static func oldSources(_ foods: [(name: String, micros: [Micro])], others: [(name: String, micros: [Micro])] = [])
    -> [MicroWithSources]
  {
    let filled = Micros.fillCombined(foods.map(\.micros))
    let lists = foods.enumerated().map { (name: $1.name, micros: filled[$0]) } + others
    return Micros.merge(lists.flatMap(\.micros)).map { total in
      let k = Micros.sameNutrient(total)
      var order: [String] = []
      var byName: [String: (name: String, amount: Double)] = [:]
      for l in lists {
        for m in l.micros where Micros.sameNutrient(m) == k {
          let v = Micros.convert(m.amount, from: m.unit, to: total.unit) ?? 0
          if !(v > 0) { continue }
          let name = innerSpaces.replace(l.name.trimmingCharacters(in: .whitespacesAndNewlines), " ")
          let id = name.lowercased(with: Locale(identifier: "fi_FI"))
          if let prev = byName[id] {
            byName[id] = (prev.name, prev.amount + v)
          } else {
            order.append(id)
            byName[id] = (name, v)
          }
        }
      }
      let list = order.map { byName[$0]! }.enumerated().sorted { a, b in
        if a.element.amount != b.element.amount { return a.element.amount > b.element.amount }
        let c = Micros.localeCompare(a.element.name, b.element.name)
        if c != .orderedSame { return c == .orderedAscending }
        return a.offset < b.offset
      }.map {
        MicroWithSources.Source(
          name: $0.element.name, amount: $0.element.amount,
          share: total.amount > 0 ? $0.element.amount / total.amount : 0)
      }
      return MicroWithSources(micro: total, sources: list)
    }
  }

  /// Equal to the bit, NaN equal to NaN (a stored "undefined" amount).
  static func same(_ a: Double, _ b: Double) -> Bool { a.bitPattern == b.bitPattern || (a.isNaN && b.isNaN) }

  static func same(_ a: [MicroWithSources], _ b: [MicroWithSources]) -> Bool {
    a.count == b.count
      && zip(a, b).allSatisfy { x, y in
        x.micro.key == y.micro.key && x.micro.name == y.micro.name && x.micro.unit == y.micro.unit
          && same(x.micro.amount, y.micro.amount) && x.sources.count == y.sources.count
          && zip(x.sources, y.sources).allSatisfy { s, t in
            s.name == t.name && same(s.amount, t.amount) && same(s.share, t.share)
          }
      }
  }

  /// Catalogue values, custom ones in g/mg/µg (the same name across units),
  /// combined lines, zero, negative and NaN amounts, food names that differ
  /// only in case and spaces.
  @Test func sourcesAsBefore() {
    var r = SeededRandom(state: 11)
    let names = ["Kaurapuuro", "kaurapuuro", " Kaurapuuro  ", "Rahka", "Mustikka", "Ä-juoma", "ä-juoma", "Leipä"]
    let custom = ["Lutein", "lutein", "Zeaxanthin", "Lycopene", "Inositol"]
    let units = ["g", "mg", "µg", "µg", "IU"]
    func amount() -> Double {
      switch Int.random(in: 0..<20, using: &r) {
      case 0: 0
      case 1: -1
      case 2: .nan
      case 3: 10
      default: Double(Int.random(in: 1...5000, using: &r)) / 100
      }
    }
    func list() -> [Micro] {
      var out: [Micro] = []
      for _ in 0..<Int.random(in: 0...14, using: &r) {
        switch Int.random(in: 0..<6, using: &r) {
        case 0, 1, 2:
          let d = Micros.defs.randomElement(using: &r)!
          out.append(Micro(key: d.key, name: d.name, unit: d.unit, amount: amount()))
        case 3, 4:
          if let m = Micros.make(
            custom.randomElement(using: &r)!, amount(), units.randomElement(using: &r)!)
          {
            out.append(m)
          }
        default:
          if let m = Micros.make("Lutein + Zeaxanthin", amount(), "mg") { out.append(m) }
        }
      }
      return out
    }
    for _ in 0..<500 {
      let foods = (0..<Int.random(in: 0...8, using: &r)).map { _ in (name: names.randomElement(using: &r)!, micros: list()) }
      let others = (0..<Int.random(in: 0...3, using: &r)).map { _ in (name: names.randomElement(using: &r)!, micros: list()) }
      let got = Micros.sources(foods, others: others)
      let want = Self.oldSources(foods, others: others)
      #expect(Self.same(got, want), "\(foods) \(others)")
    }
  }
}
