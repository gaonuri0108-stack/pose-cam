import Foundation

/// 웹에서 쓰던 필터 계산(look.js)을 그대로 옮긴 것. 화면의 밝기·색을 재서 목표 톤 쪽으로 당긴다. 색만 바꾸므로 해상도는 그대로다.
struct Look: Codable, Equatable {
    var y: [Double], c: [Double?], sat: Double, top: Double
    var skin: Double? = nil, back: Double? = nil, max: Double? = nil, face: [Double]? = nil, pull: Double? = nil, lim: Double? = nil, part: Double? = nil
    /// 밝은 곳의 빛이 둘레로 부드럽게 번지는 정도
    var glow: Double? = nil

    static let base: [(String, Look)] = {
        let jae = Look(y: [0.070, 0.176, 0.304, 0.504, 0.668, 0.767, 0.858], c: [-0.016, 0.008, -0.021, 0.009, -0.020, 0.013], sat: 0.050, top: 0.945, skin: 0.64, back: 0.1, max: 0.7, face: [-0.045, 0.046])
        var soft = jae; soft.part = 0.5
        return [
            ("재원", jae), ("재원 순한맛", soft),
            ("뽀용", Look(y: [0.046, 0.117, 0.282, 0.452, 0.653, 0.777, 0.887], c: [-0.011, 0.014, -0.017, 0.011, -0.008, 0.010], sat: 0.071, top: 0.974, skin: 0.62, back: 0, max: 0.6, face: [-0.056, 0.063], glow: 0.34)),
            ("소현", Look(y: [0.073, 0.124, 0.216, 0.347, 0.596, 0.761, 0.886], c: [-0.020, 0.011, -0.026, 0.010, -0.019, 0.012], sat: 0.053, top: 0.966, skin: 0.63, back: 0, max: 0.7, face: [-0.053, 0.054])),
            ("로즐린", Look(y: [0.064, 0.174, 0.399, 0.591, 0.703, 0.801, 0.911], c: [-0.006, 0.006, -0.021, 0.014, -0.016, 0.007], sat: 0.042, top: 0.985, skin: 0.63, back: 0, max: 0.7, face: [-0.054, 0.049])),
            ("레인", Look(y: [0.053, 0.125, 0.267, 0.560, 0.751, 0.853, 0.925], c: [-0.009, 0.008, -0.031, 0.021, -0.027, 0.016], sat: 0.042, top: 0.985, skin: 0.65, back: 0, max: 0.7, face: [-0.046, 0.039])),
            ("누이수", Look(y: [0.066, 0.129, 0.229, 0.408, 0.625, 0.779, 0.935], c: [-0.016, 0.007, -0.014, 0.008, -0.011, 0.005], sat: 0.045, top: 0.985, skin: 0.60, back: 0, max: 0.7, face: [-0.052, 0.052])),
            ("큐들", Look(y: [0.067, 0.110, 0.181, 0.423, 0.730, 0.834, 0.936], c: [-0.008, 0.009, -0.023, 0.011, -0.019, 0.006], sat: 0.034, top: 0.985, skin: 0.71, back: 0, max: 0.7, face: [-0.046, 0.053])),
            ("크림", Look(y: [0.082, 0.205, 0.461, 0.665, 0.803, 0.872, 0.932], c: [-0.007, 0.007, -0.022, 0.015, -0.019, 0.008], sat: 0.037, top: 0.975)),
            ("따뜻", Look(y: [0.065, 0.128, 0.294, 0.535, 0.698, 0.816, 0.915], c: [-0.013, 0.010, -0.030, 0.020, -0.027, 0.017], sat: 0.053, top: 0.970)),
            ("차분", Look(y: [0.054, 0.106, 0.192, 0.366, 0.559, 0.699, 0.847], c: [-0.011, 0.005, -0.016, 0.008, -0.013, 0.006], sat: 0.046, top: 0.960)),
            ("디카 낮", Look(y: [0.123, 0.204, 0.308, 0.481, 0.640, 0.793, 0.963], c: [-0.010, 0.002, -0.014, 0.006, -0.009, 0.006], sat: 0.039, top: 0.995, skin: 0.82, back: 0.5, face: [-0.035, 0.052], pull: 0.6, lim: 0.09)),
            ("디카 밤", Look(y: [0.042, 0.094, 0.149, 0.260, 0.446, 0.726, 0.909], c: [-0.009, 0.011, 0.004, 0.012, -0.005, 0.007], sat: 0.028, top: 0.985, skin: 0.82, back: 1.7, face: [-0.040, 0.052], pull: 0.5, lim: 0.08)),
            ("디카 살구", Look(y: [0.051, 0.102, 0.241, 0.447, 0.608, 0.694, 0.804], c: [-0.014, 0.019, -0.030, 0.019, -0.017, 0.009], sat: 0.059, top: 0.97, skin: 0.75, back: 0.8, face: [-0.048, 0.050], pull: 0.6, lim: 0.09)),
        ]
    }()
}

@inline(__always) func clamp<T: Comparable>(_ v: T, _ a: T, _ b: T) -> T { min(b, max(a, v)) }
/// 자바스크립트의 Math.round와 같은 반올림
@inline(__always) private func jsRound(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }

/// 그림 한 장을 잰 값: 밝기 분포 7점, 무채색 면의 색, 채도, 얼굴
struct Tone: Codable {
    struct Face: Codable { var b, c, y, x, v, r: Double }
    var y: [Double], c: [Double?], sat: Double, k: Face?
    static let pct = [0.02, 0.10, 0.25, 0.50, 0.75, 0.90, 0.98]

    /// 48×64 BGRA 그림을 잰다
    init(bgra d: UnsafePointer<UInt8>, stride: Int) {
        let n = 48 * 64
        var ys = [Float](repeating: 0, count: n), z = [Double](repeating: 0, count: 9), ks: [Double] = []
        var sat = 0.0, kw = 0.0, kx = 0.0, ky = 0.0, kb = 0.0, kr = 0.0
        for j in 0..<64 { for i in 0..<48 {
            let p = d + j * stride + i * 4, b = Double(p[0]) / 255, g = Double(p[1]) / 255, r = Double(p[2]) / 255
            let y = 0.299 * r + 0.587 * g + 0.114 * b, cb = (b - y) * 0.564, cr = (r - y) * 0.713, s = (cb * cb + cr * cr).squareRoot(), q = y < 0.33 ? 0 : y < 0.66 ? 3 : 6
            ys[j * 48 + i] = Float(y); sat += s
            if y > 0.25, cr > 0.018, cr < 0.13, cb < -0.012, cb > -0.12, cr > -cb * 0.45, cr < -cb * 2.6 {
                let px = (Double(i) + 0.5) / 48, py = (Double(j) + 0.5) / 64, w = exp(-((px - 0.5) * (px - 0.5) + (py - 0.42) * (py - 0.42)) * 7)
                if w > 0.25 { ks.append(y); kb += w * cb; kr += w * cr; kw += w; kx += w * px; ky += w * py }
            }
            if s < 0.06 { z[q] += cb; z[q + 1] += cr; z[q + 2] += 1 }
        } }
        ys.sort(); let N = Double(n)
        self.y = Tone.pct.map { Double(ys[jsRound($0 * (N - 1))]) }
        var cs: [Double?] = []
        for q in [0, 3, 6] { let m = z[q + 2]; if m > N * 0.03 { cs.append(z[q] / m); cs.append(z[q + 1] / m) } else { cs.append(nil); cs.append(nil) } }
        self.c = cs
        self.sat = sat / N
        if Double(ks.count) > N * 0.012 {
            ks.sort()
            k = Face(b: kb / kw, c: kr / kw, y: ks[min(ks.count - 1, jsRound(Double(ks.count) * 0.5))], x: clamp(kx / kw, 0.3, 0.7), v: clamp(ky / kw, 0.25, 0.62), r: clamp((Double(ks.count) / N).squareRoot() * 0.9, 0.18, 0.34))
        } else { k = nil }
    }

    /// 화면이 갑자기 튀지 않게 전 값과 섞는다
    func mixed(from a: Tone?, _ t: Double) -> Tone {
        guard let a = a else { return self }
        var o = self
        o.y = zip(a.y, y).map { $0 + ($1 - $0) * t }
        o.c = zip(a.c, c).map { p, q in p != nil && q != nil ? p! + (q! - p!) * t : q }
        o.sat = a.sat + (sat - a.sat) * t
        if let p = a.k, let q = k { let m = { (u: Double, v: Double) in u + (v - u) * t * 0.6 }; o.k = Face(b: m(p.b, q.b), c: m(p.c, q.c), y: m(p.y, q.y), x: m(p.x, q.x), v: m(p.v, q.v), r: m(p.r, q.r)) } else { o.k = k ?? a.k }
        return o
    }

    /// 세로 화면 기준 얼굴 위치를, 폰을 눕혀 찍은 사진(바로 선 방향) 기준으로 옮긴다
    func turned(_ side: Int) -> Tone { guard side != 0, var f = k else { return self }; let (x, v) = (f.x, f.v); if side > 0 { f.x = v; f.v = 1 - x } else { f.x = 1 - v; f.v = x }; var o = self; o.k = f; return o }
}

extension Look {
    /// 이 톤을 닮고 싶은 사진(들)로 만든 필터
    init?(from list: [Tone]) {
        guard !list.isEmpty else { return nil }
        let mid: ([Double?]) -> Double? = { a in let v = a.compactMap { $0 }.sorted(); return v.isEmpty ? nil : (v[(v.count - 1) >> 1] + v[v.count >> 1]) / 2 }
        let y = (0..<7).map { i in mid(list.map { $0.y[i] })! }
        self.init(y: y, c: (0..<6).map { i in mid(list.map { $0.c[i] }) }, sat: mid(list.map { $0.sat })!, top: clamp(y[6] + 0.087, 0.93, 0.985))
    }
}

/// 셰이더에 넘기는 값: 밝기 곡선 256칸 + 색 이동
struct Plan {
    var lut: [Float], S = 1.0, fl = [0.0, 0, 0.5, 0.5, 1], sk = [1.0, 1], c = [Double](repeating: 0, count: 6)
    static let flat = Plan(lut: (0..<256).map { Float($0) / 255 })
    private static let bell: [Double] = (-26...26).map { exp(-Double($0 * $0) / 288) }

    init(lut: [Float]) { self.lut = lut }
    init(_ m: Tone, _ t: Look, amt a: Double) {
        let amt = a * (t.part ?? 1), pull = t.pull ?? 0.8, lim = t.lim ?? 0.125
        var xs = [0.0], v = [0.012]
        for (i, x0) in m.y.enumerated() { let x = max(x0, xs.last! + 0.012); if x > 0.97 { continue }; xs.append(x); v.append(x + clamp((t.y[i] - x) * pull, -lim, lim)) }
        xs.append(1); v.append(t.top)
        for i in stride(from: v.count - 2, to: 0, by: -1) { v[i] = min(v[i], v[i + 1] - (xs[i + 1] - xs[i]) * 0.5) }
        for i in 1..<v.count { v[i] = max(v[i], v[i - 1] + (xs[i] - xs[i - 1]) * 0.5) }
        var raw = [Double](repeating: 0, count: 256), j = 0
        for i in 0..<256 { let x = Double(i) / 255; while j < xs.count - 2 && x > xs[j + 1] { j += 1 }; raw[i] = v[j] + (v[j + 1] - v[j]) * (x - xs[j]) / (xs[j + 1] - xs[j]) }
        let sum = Plan.bell.reduce(0, +)
        lut = (0..<256).map { i in
            var s = 0.0
            for k in -26...26 { let q = i + k, y = q < 0 ? 2 * raw[0] - raw[-q] : q > 255 ? 2 * raw[255] - raw[510 - q] : raw[q]; s += y * Plan.bell[k + 26] }
            let x = Double(i) / 255; return Float(clamp(x + (s / sum - x) * amt, 0, 1))
        }
        S = 1 + (clamp(t.sat / max(m.sat, 0.005), 0.66, 1.1) - 1) * 0.8 * amt
        let k = m.k ?? Tone.Face(b: 0, c: 0, y: 0.5, x: 0.5, v: 0.44, r: 0.28)
        if let skin = t.skin {
            let now = Double(lut[jsRound(k.y * 255)]), goal = max(skin, min(0.74, m.k?.y ?? 0))
            fl = [clamp(log2((-log2(1 - goal * goal)) / (-log2(1 - pow(min(0.9, now), 2)))), -0.15, m.k != nil ? (t.max ?? 1.15) : 0.3) * amt, (t.back ?? 0) * amt, k.x, k.v, k.r]
        }
        for i in 0..<6 { if let x = t.c[i], let q = m.c[i] { c[i] = clamp((x - q * S) * 0.85, -0.032, 0.032) * amt } }
        if let f = m.k {
            let tb = t.face?[0] ?? -0.046, tr = t.face?[1] ?? 0.046, w = clamp((f.y - 0.5) / 0.3, 0, 1)
            let (S1, c1) = (S, c), at = { (i: Int) in (i == 0 ? f.b : f.c) * S1 + c1[2 + i] * (1 - w) + c1[4 + i] * w }
            sk = [1 + (clamp(tb / min(-0.012, at(0)), 0.5, 1.25) - 1) * 0.85 * amt, 1 + (clamp(tr / max(0.014, at(1)), 0.6, 1.5) - 1) * 0.85 * amt]
        }
    }
}
