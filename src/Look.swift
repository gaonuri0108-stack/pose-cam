import Foundation

/// 웹에서 쓰던 필터 계산(look.js)을 그대로 옮긴 것. 화면의 밝기·색을 재서 목표 톤 쪽으로 당긴다. 색만 바꾸므로 해상도는 그대로다.
struct Look: Codable, Equatable {
    var y: [Double], c: [Double?], sat: Double, top: Double
    var skin: Double? = nil, back: Double? = nil, max: Double? = nil, face: [Double]? = nil, pull: Double? = nil, lim: Double? = nil, part: Double? = nil
    /// 그 사람 사진들이 원래 들쭉날쭉한 폭(가운데 절반의 반). 이 안에 있는 장면은 살살만 건드린다
    var r: [Double]? = nil, rs: Double? = nil, rk: Double? = nil

    static let base: [(String, Look)] = {
        // 값은 모두 그 필터의 사진을 한 장씩 재서 낸 중앙값. r·rs·rk는 사진마다 들쭉날쭉한 폭
        let jae = Look(y: [0.061, 0.161, 0.300, 0.500, 0.663, 0.772, 0.871], c: [-0.015, 0.007, -0.020, 0.010, -0.020, 0.013], sat: 0.057, top: 0.961, skin: 0.599, back: 0, max: 0.6, face: [-0.060, 0.085], r: [0.020, 0.051, 0.070, 0.070, 0.059, 0.035, 0.028], rs: 0.013, rk: 0.073)
        var soft = jae; soft.part = 0.5
        return [
            ("재원", jae), ("재원 순한맛", soft),
            ("뽀용", Look(y: [0.054, 0.124, 0.293, 0.454, 0.656, 0.769, 0.887], c: [-0.011, 0.013, -0.017, 0.012, -0.007, 0.010], sat: 0.071, top: 0.977, skin: 0.593, back: 0, max: 0.6, face: [-0.067, 0.107], r: [0.015, 0.040, 0.080, 0.060, 0.045, 0.047, 0.033], rs: 0.010, rk: 0.074)),
            ("소현", Look(y: [0.067, 0.115, 0.201, 0.393, 0.600, 0.785, 0.891], c: [-0.018, 0.012, -0.024, 0.002, -0.019, 0.012], sat: 0.057, top: 0.981, skin: 0.708, back: 0, max: 0.6, face: [-0.060, 0.086], r: [0.007, 0.023, 0.035, 0.068, 0.053, 0.067, 0.060], rs: 0.007, rk: 0.026)),
            ("로즐린", Look(y: [0.048, 0.155, 0.304, 0.569, 0.696, 0.817, 0.910], c: [-0.006, 0.007, -0.021, 0.015, -0.016, 0.008], sat: 0.043, top: 0.990, skin: 0.616, back: 0, max: 0.6, face: [-0.060, 0.090], r: [0.015, 0.081, 0.155, 0.122, 0.082, 0.058, 0.055], rs: 0.011, rk: 0.056)),
            ("레인", Look(y: [0.049, 0.119, 0.267, 0.559, 0.754, 0.855, 0.928], c: [-0.009, 0.008, -0.031, 0.020, -0.027, 0.016], sat: 0.042, top: 0.990, skin: 0.638, back: 0, max: 0.6, face: [-0.060, 0.095], r: [0.019, 0.038, 0.084, 0.086, 0.067, 0.040, 0.024], rs: 0.008, rk: 0.079)),
            ("누이수", Look(y: [0.058, 0.123, 0.224, 0.404, 0.620, 0.786, 0.947], c: [-0.016, 0.006, -0.013, 0.008, -0.010, 0.005], sat: 0.045, top: 0.990, skin: 0.522, back: 0, max: 0.6, face: [-0.055, 0.077], r: [0.014, 0.023, 0.038, 0.048, 0.058, 0.062, 0.040], rs: 0.012, rk: 0.092)),
            ("큐들", Look(y: [0.060, 0.106, 0.173, 0.405, 0.712, 0.832, 0.939], c: [-0.008, 0.009, -0.024, 0.013, -0.020, 0.006], sat: 0.034, top: 0.990, skin: 0.742, back: 0, max: 0.6, face: [-0.047, 0.065], r: [0.034, 0.039, 0.047, 0.126, 0.070, 0.056, 0.028], rs: 0.009, rk: 0.029)),
            ("크림", Look(y: [0.087, 0.231, 0.462, 0.666, 0.799, 0.874, 0.931], c: [-0.008, 0.007, -0.016, 0.010, -0.017, 0.007], sat: 0.036, top: 0.990, skin: 0.583, back: 0, max: 0.6, face: [-0.049, 0.071], r: [0.026, 0.074, 0.089, 0.043, 0.045, 0.041, 0.038], rs: 0.013, rk: 0.067)),
            ("따뜻", Look(y: [0.065, 0.144, 0.300, 0.512, 0.688, 0.815, 0.926], c: [-0.014, 0.008, -0.025, 0.017, -0.018, 0.010], sat: 0.056, top: 0.990, skin: 0.619, back: 0, max: 0.6, face: [-0.055, 0.081], r: [0.020, 0.045, 0.060, 0.045, 0.046, 0.043, 0.044], rs: 0.012, rk: 0.077)),
            ("차분", Look(y: [0.050, 0.099, 0.180, 0.366, 0.580, 0.732, 0.858], c: [-0.011, 0.007, -0.016, 0.012, -0.011, 0.008], sat: 0.051, top: 0.948, skin: 0.589, back: 0, max: 0.6, face: [-0.056, 0.089], r: [0.023, 0.032, 0.047, 0.075, 0.054, 0.058, 0.077], rs: 0.017, rk: 0.095)),
            ("디카 낮", Look(y: [0.118, 0.207, 0.324, 0.489, 0.647, 0.790, 0.940], c: [-0.005, 0.002, -0.013, 0.006, -0.010, 0.008], sat: 0.034, top: 0.990, skin: 0.707, back: 0.3, max: 0.6, face: [-0.030, 0.064], r: [0.023, 0.022, 0.048, 0.047, 0.038, 0.073, 0.052], rs: 0.010, rk: 0.068)),
            ("디카 밤", Look(y: [0.038, 0.091, 0.147, 0.257, 0.445, 0.735, 0.917], c: [-0.009, 0.011, 0.005, 0.011, -0.006, 0.007], sat: 0.028, top: 0.990, skin: 0.859, back: 1.2, max: 0.6, face: [-0.030, 0.055], r: [0.020, 0.020, 0.032, 0.051, 0.067, 0.027, 0.023], rs: 0.004, rk: 0.001)),
            ("디카 살구", Look(y: [0.042, 0.099, 0.238, 0.448, 0.612, 0.695, 0.809], c: [-0.014, 0.019, -0.029, 0.019, -0.017, 0.009], sat: 0.059, top: 0.930, skin: 0.640, back: 0.4, max: 0.6, face: [-0.058, 0.074], r: [0.016, 0.040, 0.094, 0.076, 0.049, 0.056, 0.039], rs: 0.014, rk: 0.060)),
        ]
    }()
}

@inline(__always) func clamp<T: Comparable>(_ v: T, _ a: T, _ b: T) -> T { min(b, max(a, v)) }
/// 자바스크립트의 Math.round와 같은 반올림
@inline(__always) private func jsRound(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }

/// 그림 한 장을 잰 값: 밝기 분포 7점, 무채색 면의 색, 채도, 얼굴
struct Tone: Codable {
    struct Face: Codable {
        var b, c, y, x, v, r: Double
        /// 얼굴이 보이는 정도. 얼굴이 사라지면 천천히 0으로 간다
        var w: Double? = nil
    }
    var y: [Double], c: [Double?], sat: Double, k: Face?
    static let pct = [0.02, 0.10, 0.25, 0.50, 0.75, 0.90, 0.98]

    /// 48×64 BGRA 그림을 잰다
    init(bgra d: UnsafePointer<UInt8>, stride: Int) {
        let n = 48 * 64
        var ys = [Float](repeating: 0, count: n), z = [Double](repeating: 0, count: 9)
        var sat = 0.0
        for j in 0..<64 { for i in 0..<48 {
            let p = d + j * stride + i * 4, b = Double(p[0]) / 255, g = Double(p[1]) / 255, r = Double(p[2]) / 255
            let y = 0.299 * r + 0.587 * g + 0.114 * b, cb = (b - y) * 0.564, cr = (r - y) * 0.713, s = (cb * cb + cr * cr).squareRoot(), q = y < 0.33 ? 0 : y < 0.66 ? 3 : 6
            ys[j * 48 + i] = Float(y); sat += s
            if s < 0.06 { z[q] += cb; z[q + 1] += cr; z[q + 2] += 1 }
        } }
        ys.sort(); let N = Double(n)
        self.y = Tone.pct.map { Double(ys[jsRound($0 * (N - 1))]) }
        var cs: [Double?] = []
        for q in [0, 3, 6] { let m = z[q + 2]; if m > N * 0.03 { cs.append(z[q] / m); cs.append(z[q + 1] / m) } else { cs.append(nil); cs.append(nil) } }
        self.c = cs
        self.sat = sat / N
        k = nil
    }

    /// 화면이 갑자기 튀지 않게 전 값과 섞는다
    func mixed(from a: Tone?, _ t: Double) -> Tone {
        guard let a = a else { return self }
        var o = self
        o.y = zip(a.y, y).map { $0 + ($1 - $0) * t }
        o.c = zip(a.c, c).map { p, q in p != nil && q != nil ? p! + (q! - p!) * t : q }
        o.sat = a.sat + (sat - a.sat) * t
        if let p = a.k, let q = k { let m = { (u: Double, v: Double) in u + (v - u) * t * 0.6 }; o.k = Face(b: m(p.b, q.b), c: m(p.c, q.c), y: m(p.y, q.y), x: m(p.x, q.x), v: m(p.v, q.v), r: m(p.r, q.r), w: m(p.w ?? 1, q.w ?? 1)) } else if var p = a.k { p.w = (p.w ?? 1) * (1 - t); o.k = p.w! < 0.03 ? nil : p } else { o.k?.w = 1 }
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
        // 얼굴이 있는 사진으로 만들면 얼굴 밝기와 색도 잰 값으로
        let k = list.compactMap { $0.k }; if let a = mid(k.map { $0.y }), let b = mid(k.map { $0.b }), let c = mid(k.map { $0.c }) { skin = a; face = [b, c]; max = 0.6; rk = 0.05 }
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
        let near = { (d: Double, r: Double?) -> Double in guard let r = r else { return d * pull }; let a = abs(d); return (d < 0 ? -1 : 1) * (min(a, r) * 0.5 + max(0, a - r) * 0.8) }
        var xs = [0.0], v = [0.012]
        for (i, x0) in m.y.enumerated() { let x = max(x0, xs.last! + 0.012); if x > 0.97 { continue }; xs.append(x); v.append(x + clamp(near(t.y[i] - x, t.r?[i]), -lim, lim)) }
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
        let was = max(m.sat, 0.005); S = clamp(t.rs != nil ? 1 + near(t.sat - was, t.rs) / was : 1 + (clamp(t.sat / was, 0.66, 1.1) - 1) * 0.8, 0.7, 1.25); S = 1 + (S - 1) * amt
        // 얼굴이 있을 때만 얼굴 밝기를 맞춘다. 이미 그 사람 사진들만큼 밝으면 건드리지 않는다
        if let skin = t.skin, let k = m.k {
            let now = clamp(Double(lut[jsRound(k.y * 255)]), 0.05, 0.92), goal = now >= skin ? now : clamp(Swift.max(now + near(skin - now, t.rk), min(k.y, skin)), 0.05, 0.92), w = (k.w ?? 1) * amt
            fl = [clamp(log2(log2(1 - goal * goal) / log2(1 - now * now)), 0, t.max ?? 0.7) * w, (t.back ?? 0) * w, k.x, k.v, k.r]
        }
        for i in 0..<6 { if let x = t.c[i], let q = m.c[i] { c[i] = clamp((x - q * S) * 0.85, -0.032, 0.032) * amt } }
        if t.face != nil, let f = m.k {
            let tb = t.face?[0] ?? f.b, tr = t.face?[1] ?? f.c, w = clamp((f.y - 0.5) / 0.3, 0, 1)
            let grow = pow(clamp(Double(lut[jsRound(f.y * 255)]) / max(f.y, 0.02), 0.8, 1.45), 0.8), on = (f.w ?? 1) * amt
            let (S1, c1) = (S, c), at = { (i: Int) in (i == 0 ? f.b : f.c) * S1 * grow + c1[2 + i] * (1 - w) + c1[4 + i] * w }
            sk = [1 + (clamp(tb / min(-0.012, at(0)), 0.5, 1.25) - 1) * 0.85 * on, 1 + (clamp(tr / max(0.014, at(1)), 0.6, t.rk != nil ? 1.18 : 1.5) - 1) * 0.85 * on]
        }
    }
}
