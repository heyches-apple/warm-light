import Foundation
@testable import ScreenLightCore

/// Synthetic, deterministic touch traces (ACCEPTANCE "Test fixtures").
/// All coordinates are points in a 390×844 portrait screen unless a size is given.
enum Trace {
    static let size = Size(390, 844)
    static let center = Point(195, 422)

    /// Straight drag from `from` by (dx, dy) over `duration` seconds at `hz`, optional deterministic
    /// jitter `noise(i) -> (x, y)`, ending with a lift at the final point (`holdBeforeLift` later).
    static func drag(from: Point = center, dx: Double, dy: Double, duration: Double, hz: Double = 120,
                     start: Double = 1_000, size: Size = size, holdBeforeLift: Double = 0,
                     noise: ((Int) -> (Double, Double))? = nil) -> [TouchInput] {
        var out: [TouchInput] = [.began(from, time: start, touchCount: 1, size: size)]
        let steps = max(1, Int((duration * hz).rounded()))
        var last = from
        for i in 1...steps {
            let f = Double(i) / Double(steps)
            let n = noise?(i) ?? (0, 0)
            last = Point(from.x + dx * f + n.0, from.y + dy * f + n.1)
            out.append(.moved(last, time: start + duration * f, touchCount: 1))
        }
        out.append(.ended(last, time: start + duration + holdBeforeLift, remainingTouches: 0))
        return out
    }

    static func tap(at p: Point = center, start: Double = 1_000, duration: Double = 0.08) -> [TouchInput] {
        [.began(p, time: start, touchCount: 1, size: size),
         .ended(p, time: start + duration, remainingTouches: 0)]
    }

    /// Two taps; `gap` is from the first release to the second touch-down.
    static func doubleTap(at p: Point = center, start: Double = 1_000, gap: Double = 0.12) -> [TouchInput] {
        tap(at: p, start: start) + tap(at: Point(p.x + 3, p.y - 2), start: start + 0.08 + gap)
    }

    /// Stationary hold with sub-dead-zone tremor, released after `duration`.
    static func hold(at p: Point = center, start: Double = 1_000, duration: Double) -> [TouchInput] {
        var out: [TouchInput] = [.began(p, time: start, touchCount: 1, size: size)]
        var t = start + 0.05
        var i = 0
        while t < start + duration {
            let wobble = Double(i % 3) - 1   // -1, 0, 1 points
            out.append(.moved(Point(p.x + wobble, p.y - wobble), time: t, touchCount: 1))
            t += 0.05; i += 1
        }
        out.append(.ended(p, time: start + duration, remainingTouches: 0))
        return out
    }

    /// Deterministic pseudo-random jitter in ±amplitude (no global RNG state).
    static func jitter(amplitude: Double, seed: Int = 7) -> (Int) -> (Double, Double) {
        func unit(_ v: Double) -> Double { let f = v - v.rounded(.down); return f * 2 - 1 }
        return { i in
            (unit(sin(Double(i * 129_898 + seed)) * 43_758.5453) * amplitude,
             unit(sin(Double(i * 78_233 + seed * 3)) * 12_345.6789) * amplitude)
        }
    }
}
