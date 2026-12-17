// Least squares and the Bayesian linear fit behind Insights → Substances
// and sleep (step 7b): leastSquares and
// bayesLinear (Householder QR on scaled columns). The t
// distribution isn't ported: since Phase 15 the app shows credible
// intervals (± 1.96 posterior SD), not t-based confidence intervals.
import Foundation

/// A least squares fit.
public struct LeastSquaresFit: Sendable, Equatable {
  public let coef: [Double]
  public let se: [Double]
  /// σ² (XᵀX)⁻¹.
  public let cov: [[Double]]
  public let n: Int
  /// n − p.
  public let df: Int
  public let sigma: Double
  public let r2: Double
}

/// A Bayesian linear fit: posterior means, SDs and covariance.
public struct BayesFit: Sendable, Equatable {
  public let coef: [Double]
  public let sd: [Double]
  public let cov: [[Double]]
  public let n: Int
  public let sigma: Double
}

/// JavaScript's Math.hypot over a list (V8: scaled by the largest, Kahan-summed).
func jsHypot(_ xs: [Double]) -> Double {
  var top = 0.0
  for x in xs {
    let a = abs(x)
    if a.isInfinite { return .infinity }
    if a.isNaN { return .nan }
    top = max(top, a)
  }
  if top == 0 { return 0 }
  var sum = 0.0
  var compensation = 0.0
  for x in xs {
    let r = abs(x) / top
    let summand = r * r - compensation
    let preliminary = sum + summand
    compensation = (preliminary - sum) - summand
    sum = preliminary
  }
  return sum.squareRoot() * top
}

public enum Regression {
  /// Columns this close to a combination of the others make the fit fail.
  static let rankTol = 1e-10

  /// Least squares fit of y on the columns of X (n × p, n > p); nil when the
  /// columns are linearly dependent or there are no residual degrees of freedom.
  public static func leastSquares(_ X: [[Double]], _ y: [Double]) -> LeastSquaresFit? {
    let n = X.count
    let p = n > 0 ? X[0].count : 0
    guard p > 0, n > p, y.count == n else { return nil }
    let scale = (0..<p).map { j in jsHypot(X.map { $0[j] }) }
    guard scale.allSatisfy({ $0 > 0 && $0.isFinite }) else { return nil }
    var A = X.map { r in (0..<p).map { r[$0] / scale[$0] } }
    var b = y

    var diag: [Double] = []
    for k in 0..<p {
      var norm = 0.0
      for i in k..<n { norm = hypot(norm, A[i][k]) }
      let alpha = A[k][k] > 0 ? -norm : norm
      var v = (0..<(n - k)).map { A[k + $0][k] }
      v[0] -= alpha
      let vv = v.reduce(0) { $0 + $1 * $1 }
      if vv > 0 {
        for j in k..<p {
          var d = 0.0
          for i in k..<n { d += v[i - k] * A[i][j] }
          let f = 2 * d / vv
          for i in k..<n { A[i][j] -= f * v[i - k] }
        }
        var d = 0.0
        for i in k..<n { d += v[i - k] * b[i] }
        let f = 2 * d / vv
        for i in k..<n { b[i] -= f * v[i - k] }
      }
      diag.append(abs(A[k][k]))
    }
    let maxDiag = diag.max()!
    if diag.contains(where: { $0 <= rankTol * maxDiag }) { return nil }

    var rinv = Array(repeating: Array(repeating: 0.0, count: p), count: p)
    for j in 0..<p {
      rinv[j][j] = 1 / A[j][j]
      var i = j - 1
      while i >= 0 {
        var s = 0.0
        for k in (i + 1)...j { s += A[i][k] * rinv[k][j] }
        rinv[i][j] = -s / A[i][i]
        i -= 1
      }
    }
    let coef = (0..<p).map { i -> Double in
      var s = 0.0
      for k in i..<p { s += rinv[i][k] * b[k] }
      return s / scale[i]
    }

    var rss = 0.0
    for i in 0..<n {
      var fit = 0.0
      for j in 0..<p { fit += X[i][j] * coef[j] }
      rss += (y[i] - fit) * (y[i] - fit)
    }
    let df = n - p
    let s2 = rss / Double(df)
    let cov = (0..<p).map { i in
      (0..<p).map { j -> Double in
        var s = 0.0
        for k in max(i, j)..<p { s += rinv[i][k] * rinv[j][k] }
        return (s2 * s) / (scale[i] * scale[j])
      }
    }
    let my = y.reduce(0, +) / Double(n)
    let tss = y.reduce(0) { $0 + ($1 - my) * ($1 - my) }
    return LeastSquaresFit(
      coef: coef, se: cov.indices.map { cov[$0][$0].squareRoot() }, cov: cov, n: n, df: df, sigma: s2.squareRoot(),
      r2: tss > 0 ? 1 - rss / tss : 0)
  }

  /// Bayesian linear regression with independent normal priors centred on 0
  /// (`priorSd[j]` nil = flat), solved as least squares with one pseudo-row
  /// per prior; σ² estimated from the residuals (up to three passes).
  public static func bayesLinear(_ X: [[Double]], _ y: [Double], priorSd: [Double?]) -> BayesFit? {
    let n = X.count
    let p = n > 0 ? X[0].count : 0
    guard p > 0, y.count == n, priorSd.count == p else { return nil }
    let my = y.reduce(0, +) / Double(n)
    var s2 = n > 1 ? y.reduce(0) { $0 + ($1 - my) * ($1 - my) } / Double(n - 1) : 1
    if !(s2 > 0) { s2 = 1e-12 }
    var out: BayesFit?
    for _ in 0..<3 {
      var xa = X
      var ya = y
      for (j, tau) in priorSd.enumerated() {
        guard let tau, tau > 0 else { continue }
        var row = Array(repeating: 0.0, count: p)
        row[j] = s2.squareRoot() / tau
        xa.append(row)
        ya.append(0)
      }
      guard let fit = leastSquares(xa, ya) else { return nil }
      let k = fit.sigma > 0 ? s2 / (fit.sigma * fit.sigma) : 0
      let cov = fit.cov.map { $0.map { $0 * k } }
      out = BayesFit(
        coef: fit.coef, sd: cov.indices.map { max(0, cov[$0][$0]).squareRoot() }, cov: cov, n: n, sigma: s2.squareRoot())
      var rss = 0.0
      for (i, r) in X.enumerated() {
        var f = 0.0
        for (j, v) in r.enumerated() { f += v * fit.coef[j] }
        rss += (y[i] - f) * (y[i] - f)
      }
      let next = n > p ? rss / Double(n - p) : s2
      if abs(next - s2) <= 1e-9 * max(1, s2) { break }
      s2 = max(next, 1e-12)
    }
    return out
  }
}
