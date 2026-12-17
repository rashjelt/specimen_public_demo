// A speed limit in a test times the work's own cost: the calling thread's
// CPU time. Wall-clock time also counts waiting for a core and for a database
// queue another test holds, and a full `swift test` runs hundreds of tests at
// once beside other sessions' builds (2026-11-28: a food search taking 250 ms
// alone measured over 1 s, the demo's 4 s over 20 s). The code timed here runs
// on the calling thread (GRDB's `read`/`write` are `DispatchQueue.sync`).
import Darwin

/// `body`'s result, the calling thread's CPU time and the wall-clock time, in ms.
func timed<T>(_ body: () throws -> T) rethrows -> (value: T, cpuMs: Double, wallMs: Double) {
  let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
  let wall = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
  let value = try body()
  return (
    value, Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1e6,
    Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - wall) / 1e6
  )
}
