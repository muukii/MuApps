import Foundation

// Checks the production CandleFlame model. Run from the repository root:
//   Apps/AmbientLight/Tools/CandleFlame/verify.sh
// Pass a CSV path as the first argument to also write a 60-second trace.

/// An unmet motion or safety contract of the candle model.
enum VerificationError: Error {
  case failed(String)
}

func require(_ condition: Bool, _ message: String) throws {
  if !condition { throw VerificationError.failed(message) }
}

func trace(_ flame: CandleFlame, seconds: Double, rate: Double, from start: Double = 0) -> [Float] {
  let count = Int(seconds * rate)
  return (0..<count).map { flame.sample(at: start + Double($0) / rate).intensity }
}

func percentile(_ values: [Float], _ p: Double) -> Float {
  let sorted = values.sorted()
  return sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
}

func skewness(_ values: [Float]) -> Double {
  let n = Double(values.count)
  let mean = values.reduce(0) { $0 + Double($1) } / n
  let m2 = values.reduce(0) { $0 + pow(Double($1) - mean, 2) } / n
  let m3 = values.reduce(0) { $0 + pow(Double($1) - mean, 3) } / n
  return m3 / pow(m2, 1.5)
}

func maximumStep(_ values: [Float]) -> Float {
  zip(values, values.dropFirst()).map { abs($1 - $0) }.max() ?? 0
}

/// Counts flashes in the WCAG sense, applied to the light's own output: a pair
/// of opposing changes, each at least `threshold` of full output, within any
/// one-second window. Returns the largest count found.
func maximumFlashesPerSecond(_ values: [Float], rate: Double, threshold: Float) -> Int {
  // Reduce the signal to alternating extrema that differ by at least the threshold.
  var extrema: [(index: Int, value: Float)] = [(0, values[0])]
  var direction: Float = 0
  for (index, value) in values.enumerated().dropFirst() {
    let last = extrema[extrema.count - 1]
    if direction >= 0, value > last.value, direction > 0 || value - last.value >= threshold {
      if direction > 0 { extrema[extrema.count - 1] = (index, value) } else { extrema.append((index, value)) }
      direction = 1
    } else if direction <= 0, value < last.value, direction < 0 || last.value - value >= threshold {
      if direction < 0 { extrema[extrema.count - 1] = (index, value) } else { extrema.append((index, value)) }
      direction = -1
    } else if direction > 0, last.value - value >= threshold {
      extrema.append((index, value)); direction = -1
    } else if direction < 0, value - last.value >= threshold {
      extrema.append((index, value)); direction = 1
    }
  }
  let transitions = extrema.dropFirst().map(\.index)
  let window = Int(rate)
  var best = 0
  var lower = 0
  for upper in transitions.indices {
    while transitions[upper] - transitions[lower] >= window { lower += 1 }
    best = max(best, (upper - lower + 1) / 2)
  }
  return best
}

let rate = 240.0
let minutes = 30.0

do {
  // Still air: only slow wander, no flicker.
  let still = trace(CandleFlame(draft: 0), seconds: 600, rate: rate)
  try require(still.allSatisfy(\.isFinite), "still air produced a non-finite value")
  try require(still.min()! > 0.96 && still.max()! < 1.04, "still air wandered beyond ±4%")
  try require(maximumStep(still) < 0.001, "still air changed abruptly")

  for draft: Float in [0.5, 0.75, 1] {
    let flame = CandleFlame(draft: draft)
    let values = trace(flame, seconds: minutes * 60, rate: rate)
    try require(values.allSatisfy { $0.isFinite && $0 >= 0.35 && $0 <= CandleFlame.maximumIntensity },
      "draft \(draft) left the output range")

    let mean = values.reduce(0, +) / Float(values.count)
    let step = maximumStep(values)
    let flashes = maximumFlashesPerSecond(values, rate: rate, threshold: 0.1)
    let dipped = Float(values.filter { $0 < 0.9 }.count) / Float(values.count)
    print(String(format: "draft %.2f mean %.3f p1 %.3f p5 %.3f p50 %.3f p95 %.3f max %.3f skew %+.2f below0.9 %.1f%% step %.3f flashes/s %d",
      draft, mean, percentile(values, 0.01), percentile(values, 0.05), percentile(values, 0.5),
      percentile(values, 0.95), values.max()!, skewness(values), dipped * 100, step, flashes))

    try require(skewness(values) < 0, "draft \(draft) is not skewed toward dips")
    try require(step < 0.04, "draft \(draft) jumped \(step) within 1/240 s")
    try require(flashes <= 3, "draft \(draft) exceeds three 10% flashes per second")

    let limited = trace(CandleFlame(draft: draft, limitsFlashing: true), seconds: minutes * 60, rate: rate)
    let limitedFlashes = maximumFlashesPerSecond(limited, rate: rate, threshold: 0.1)
    try require(maximumStep(limited) < 0.01, "Dim Flashing Lights still changes abruptly")
    try require(limitedFlashes <= 1, "Dim Flashing Lights still flashes")
  }

  // Changing the draft while the light runs must not jump.
  var previous = CandleFlame(draft: 0).sample(at: 100).intensity
  var settingJump: Float = 0
  for frame in 1...2400 {
    let draft = Float(frame) / 2400
    let value = CandleFlame(draft: draft).sample(at: 100 + Double(frame) / rate).intensity
    settingJump = max(settingJump, abs(value - previous))
    previous = value
  }
  print(String(format: "largest step while sweeping draft: %.3f", settingJump))
  try require(settingJump < 0.04, "sweeping the draft setting jumped \(settingJump)")

  if CommandLine.arguments.count > 1 {
    let path = CommandLine.arguments[1]
    var csv = "time,still,draft050,draft075\n"
    let flames = [CandleFlame(draft: 0), CandleFlame(draft: 0.5), CandleFlame(draft: 0.75)]
    for frame in 0..<(60 * 120) {
      let time = Double(frame) / 120
      csv += String(format: "%.4f", time)
      for flame in flames { csv += String(format: ",%.5f", flame.sample(at: time).intensity) }
      csv += "\n"
    }
    try csv.write(toFile: path, atomically: true, encoding: .utf8)
    print("wrote \(path)")
  }

  print("CandleFlame verification passed")
} catch VerificationError.failed(let message) {
  print("FAILED: \(message)")
  exit(1)
}
