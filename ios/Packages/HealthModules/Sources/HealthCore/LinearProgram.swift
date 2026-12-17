// The linear program Suggest a meal solves (MealSuggest.swift): two-phase
// simplex with Bland's rule. Checked in GoalFixtureTests.
import Foundation

// MARK: - Linear program

public enum LinearProgram {
  public enum Sense: Sendable { case le, ge, eq }
  public struct Row: Sendable {
    public var a: [Double]
    public var sense: Sense
    public var b: Double
    public init(a: [Double], sense: Sense, b: Double) {
      self.a = a
      self.sense = sense
      self.b = b
    }
  }
  public enum Result: Sendable, Equatable {
    case optimal(x: [Double], value: Double)
    case infeasible
    case unbounded
  }

  static let eps = 1e-9
  static let feasEps = 1e-6
  static let maxIter = 10_000

  public static func solve(_ c: [Double], _ rows: [Row]) -> Result {
    let n = c.count
    let norm = rows.map { r -> Row in
      guard r.b < 0 else { return r }
      let s: Sense = r.sense == .le ? .ge : r.sense == .ge ? .le : .eq
      return Row(a: r.a.map { -$0 }, sense: s, b: -r.b)
    }
    let nSlack = norm.filter { $0.sense != .eq }.count
    let nArt = norm.filter { $0.sense != .le }.count
    let cols = n + nSlack + nArt
    let isArt = { (j: Int) in j >= n + nSlack }
    var T: [[Double]] = []
    var basis: [Int] = []
    var slack = n
    var art = n + nSlack
    for r in norm {
      var row = [Double](repeating: 0, count: cols + 1)
      for j in 0..<n { row[j] = j < r.a.count ? r.a[j] : 0 }
      row[cols] = r.b
      if r.sense == .le {
        row[slack] = 1
        basis.append(slack)
        slack += 1
      } else {
        if r.sense == .ge {
          row[slack] = -1
          slack += 1
        }
        row[art] = 1
        basis.append(art)
        art += 1
      }
      T.append(row)
    }
    if nArt > 0 {
      let c1 = (0..<cols).map { isArt($0) ? 1.0 : 0 }
      _ = iterate(&T, &basis, c1, cols) { _ in true }
      var left = 0.0
      for (i, b) in basis.enumerated() where isArt(b) { left += T[i][cols] }
      if left > feasEps { return .infeasible }
      for i in T.indices where isArt(basis[i]) {
        if let j = T[i].indices.first(where: { $0 < n + nSlack && abs(T[i][$0]) > eps }) { pivot(&T, &basis, i, j) }
      }
    }
    let c2 = (0..<cols).map { $0 < n ? c[$0] : 0 }
    if iterate(&T, &basis, c2, cols, { !isArt($0) }) == false { return .unbounded }
    var x = [Double](repeating: 0, count: n)
    for (i, b) in basis.enumerated() where b < n { x[b] = max(0, T[i][cols]) }
    return .optimal(x: x, value: zip(c, x).reduce(0) { $0 + $1.0 * $1.1 })
  }

  /// true = optimal, false = unbounded.
  private static func iterate(_ T: inout [[Double]], _ basis: inout [Int], _ cost: [Double], _ cols: Int, _ allowed: (Int) -> Bool)
    -> Bool
  {
    for _ in 0..<maxIter {
      var enter = -1
      var j = 0
      while j < cols && enter < 0 {
        if allowed(j) && !basis.contains(j) {
          var d = cost[j]
          for i in T.indices { d -= cost[basis[i]] * T[i][j] }
          if d < -eps { enter = j }
        }
        j += 1
      }
      if enter < 0 { return true }
      var leave = -1
      var best = Double.infinity
      for i in T.indices {
        let a = T[i][enter]
        if a <= eps { continue }
        let ratio = T[i][cols] / a
        if ratio < best - eps || (ratio <= best + eps && leave >= 0 && basis[i] < basis[leave]) {
          best = ratio
          leave = i
        }
      }
      if leave < 0 { return false }
      pivot(&T, &basis, leave, enter)
    }
    return true
  }

  private static func pivot(_ T: inout [[Double]], _ basis: inout [Int], _ r: Int, _ c: Int) {
    let p = T[r][c]
    for j in T[r].indices { T[r][j] /= p }
    let row = T[r]
    for i in T.indices where i != r {
      let f = T[i][c]
      if abs(f) <= eps { continue }
      for j in T[i].indices { T[i][j] -= f * row[j] }
    }
    basis[r] = c
  }
}
