import ImageIO
import Photos
import SwiftUI
import UIKit

/// 설정. 바꾸면 바로 저장된다
struct Prefs: Codable, Equatable {
    var op = 0.4, timer = 0, front = false, look = "없음", amt = 1.0, ev = 0.0, ratio = "4:3", wide = false, shape = "전체", folder = "전체"
    var lines = false, flash = Camera.Flash.off, tab = "ref", open = true, big = false
}
struct Spot: Codable, Equatable { var x = 0.0, y = 0.0, s = 1.0, f = 1.0 }

struct Ref: Codable, Identifiable, Equatable {
    var id: String, folder: String, ratio: Double
    var mine: Bool? = nil
    var shape: String { ratio > 1.06 ? "가로" : ratio > 0.94 ? "정사각" : "세로" }
    private var root: URL { mine == true ? Store.docs.appendingPathComponent("refs") : Bundle.main.resourceURL!.appendingPathComponent("refs") }
    var full: URL { root.appendingPathComponent(id + ".jpg") }
    var thumb: URL { root.appendingPathComponent("t/" + id + ".jpg") }
}
/// 찍은 사진 한 장. 필터를 입히기 전 원본을 앱 안에 두어서 나중에 필터를 바꿀 수 있다
struct Taken: Codable, Identifiable, Equatable {
    var id: String, ratio: Double, look: String, amt: Double, ev: Double, tone: Tone?, ref: String?
    /// 아직 사진 앱에 저장되지 않음
    var wait: Bool? = nil
    static func == (a: Taken, b: Taken) -> Bool { a.id == b.id && a.look == b.look && a.amt == b.amt && a.ev == b.ev }
    var original: URL { Store.docs.appendingPathComponent("shots/\(id).orig") }
    var thumb: URL { Store.docs.appendingPathComponent("shots/\(id).jpg") }
}

final class Store: ObservableObject {
    static let docs: URL = {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        if let t = ProcessInfo.processInfo.environment["TEST_DIR"] { return URL(fileURLWithPath: t) }
        #endif
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }()
    static let folders = ["셀카", "거울샷", "남찍사", "카페", "전신", "디카"], shapes = ["전체", "세로", "정사각", "가로"]
    static let ratios: [(String, Double)] = [("4:3", 4.0 / 3), ("5:4", 1.25), ("1:1", 1), ("3:2", 1.5), ("16:9", 16.0 / 9)]
    static let keep = 80

    @Published var p: Prefs { didSet { if p != oldValue { save(p, "prefs") } } }
    @Published private(set) var refs: [Ref] = []
    @Published private(set) var taken: [Taken] = []
    @Published private(set) var looks: [String: Look] { didSet { save(looks, "looks") } }
    @Published var ref: Ref?
    @Published var spot = Spot()
    @Published var said: String?
    private var spots: [String: Spot], own: [Ref], hidden: Set<String>, saidNo = 0
    private let bundled = (try? Data(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("refs/index.json"))).flatMap { try? JSONDecoder().decode([Ref].self, from: $0) } ?? []
    let line = DispatchQueue(label: "photos", qos: .userInitiated)

    init() {
        p = Store.load("prefs") ?? Prefs(); looks = Store.load("looks") ?? [:]; spots = Store.load("spots") ?? [:]; own = Store.load("own") ?? []; hidden = Store.load("hidden") ?? []
        // 예전 버전은 처음부터 필터가 켜져 있었다. 새 버전을 처음 열 때 한 번만 기본 카메라 그대로로 돌린다
        if !UserDefaults.standard.bool(forKey: "plain1") { UserDefaults.standard.set(true, forKey: "plain1"); if p.look == "재원" { p.look = "없음"; save(p, "prefs") } }
        // 레퍼런스는 새로 열면 풀리므로 거기에 딸린 설정도 푼다
        if p.ratio == "사진" { p.ratio = "4:3" }; if p.look == "사진처럼" { p.look = "없음" }
        for d in ["refs/t", "shots", "looks"] { try? FileManager.default.createDirectory(at: Store.docs.appendingPathComponent(d), withIntermediateDirectories: true) }
        refs = own.reversed() + bundled.filter { !hidden.contains($0.id) }
        taken = (Store.load("taken") ?? []).filter { FileManager.default.fileExists(atPath: $0.original.path) }
    }
    private static func load<T: Decodable>(_ k: String) -> T? { UserDefaults.standard.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func save<T: Encodable>(_ v: T, _ k: String) { UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: k) }
    func say(_ t: String, _ sec: Double = 2.4) { saidNo += 1; let n = saidNo; said = t; DispatchQueue.main.asyncAfter(deadline: .now() + sec) { if n == self.saidNo { self.said = nil } } }

    // MARK: 레퍼런스
    var shown: [Ref] { refs.filter { (p.folder == "전체" || $0.folder == p.folder) && (p.shape == "전체" || $0.shape == p.shape) } }
    /// 사진을 골라도 비율은 그대로 둔다(3:4 = 기본 카메라 1배와 같은 넓이). "사진 그대로"는 비율 버튼에서 고른 그 사진에만 쓴다
    func choose(_ r: Ref?) { ref = r; spot = r.flatMap { spots[$0.id] } ?? Spot(); if p.ratio == "사진" { p.ratio = "4:3" }; if r == nil, p.look == "사진처럼" { p.look = "없음" } }
    func keepSpot() { if let r = ref { spots[r.id] = spot; save(spots, "spots") } }
    func add(_ list: [URL], to folder: String) {
        line.async {
            var got: [Ref] = []
            for u in list { autoreleasepool {
                defer { try? FileManager.default.removeItem(at: u) }
                let id = UUID().uuidString, r = Ref(id: id, folder: folder, ratio: 1, mine: true)
                guard let d = try? Data(contentsOf: u), let b = Engine.open(d, side: 1600), let t = Engine.open(d, side: 480), let f = Engine.file(b, from: nil, heic: false), let s = Engine.file(t, from: nil, heic: false), (try? f.write(to: r.full)) != nil, (try? s.write(to: r.thumb)) != nil else { return }
                var q = r; q.ratio = Double(CVPixelBufferGetWidth(b)) / Double(CVPixelBufferGetHeight(b)); got.append(q)
            } }
            DispatchQueue.main.async {
                self.own += got; self.save(self.own, "own"); self.refs = got.reversed() + self.refs
                self.say(got.count == list.count ? "레퍼런스 \(got.count)장을 넣었어요" : got.isEmpty ? "사진을 열 수 없어요" : "\(got.count)장을 넣고 \(list.count - got.count)장은 열지 못했어요")
                if let r = got.last { self.choose(r) }
            }
        }
    }
    var hiddenCount: Int { hidden.count }
    func restore() { hidden = []; save(hidden, "hidden"); refs = own.reversed() + bundled }
    func remove(_ ids: Set<String>) {
        for r in refs where ids.contains(r.id) { if r.mine == true { try? FileManager.default.removeItem(at: r.full); try? FileManager.default.removeItem(at: r.thumb) } else { hidden.insert(r.id) } }
        own.removeAll { ids.contains($0.id) }; refs.removeAll { ids.contains($0.id) }; save(own, "own"); save(hidden, "hidden"); if let r = ref, ids.contains(r.id) { choose(nil) }
    }

    // MARK: 필터
    var names: [String] { ["없음"] + Look.base.map { $0.0 } + looks.keys.sorted() + (ref != nil ? ["사진처럼"] : []) }
    /// 필터 동그라미에 보일 사진: 원작자 사진, 내 필터는 만들 때 고른 사진, ‘사진처럼’은 그 레퍼런스
    func photo(_ n: String, ref id: String? = nil) -> URL? {
        if n == "사진처럼" { return refs.first { $0.id == id ?? ref?.id }?.thumb }
        let u = Look.base.firstIndex { $0.0 == n }.map { Bundle.main.resourceURL!.appendingPathComponent(String(format: "refs/looks/l%02d.jpg", $0)) } ?? mine(n)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    private func mine(_ n: String) -> URL { Store.docs.appendingPathComponent("looks/" + Data(n.utf8).map { String(format: "%02x", $0) }.joined() + ".jpg") }
    private var likeRef: (String, Look)?
    func look(_ n: String, ref id: String? = nil) -> Look? {
        if n == "없음" { return nil }
        if n == "사진처럼" {
            guard let r = refs.first(where: { $0.id == id ?? ref?.id }) else { return nil }
            if likeRef?.0 != r.id, let d = try? Data(contentsOf: r.thumb), let b = Engine.open(d), let t = Engine.measure(b), let l = Look(from: [t]) { likeRef = (r.id, l) }
            return likeRef?.0 == r.id ? likeRef!.1 : nil
        }
        return Look.base.first { $0.0 == n }?.1 ?? looks[n]
    }
    func addLook(_ name: String, from list: [URL]) {
        line.async {
            var face: Data?
            let l = Look(from: list.compactMap { u in autoreleasepool { defer { try? FileManager.default.removeItem(at: u) }; let b = (try? Data(contentsOf: u)).flatMap { Engine.open($0, side: 640) }; if face == nil, let b = b { face = Engine.file(b, from: nil, heic: false) }; return b.flatMap(Engine.measure) } })
            let u = self.mine(name); if l != nil { try? face?.write(to: u) }
            DispatchQueue.main.async { Thumb.forget(u); if let l = l { self.looks[name] = l; self.p.look = name; self.say("필터 ‘\(name)’을 만들었어요") } else { self.say("사진을 열 수 없어요") } }
        }
    }
    func dropLook(_ n: String) { looks[n] = nil; try? FileManager.default.removeItem(at: mine(n)); if p.look == n { p.look = "없음" } }

    // MARK: 찍은 사진 → 필터 → 사진 앱
    /// 원본 화소 그대로 필터를 입혀 저장용 파일로 만든다
    func develop(_ data: Data, ratio: Double?, tone: Tone?, look: Look?, amt: Double, ev: Double, grain: Double) -> Data? {
        // 필터도 밝기도 안 건드렸으면 아이폰이 만든 사진을 그대로 쓴다(HDR·넓은 색이 남는다)
        if look == nil, abs(ev) < 0.001, grain < 0.001, let d = autoreleasepool(invoking: { Engine.trim(data, ratio) }) { return d }
        // 원본 그림은 필터를 입히자마자 놓아준다(램이 적은 6S)
        let o: CVPixelBuffer? = autoreleasepool {
            guard let b = Engine.open(data) else { return nil }
            let W = CVPixelBufferGetWidth(b), H = CVPixelBufferGetHeight(b), (w, h) = ratio.map { Engine.crop(W, H, $0) } ?? (W, H)
            return Engine.shared.render(b, w, h, tone ?? Engine.measure(b), .init(look: look, amt: amt, ev: ev, grain: grain))
        }
        return autoreleasepool { o.flatMap { Engine.file($0, from: data, heic: Store.heic) } }
    }
    static let heic: Bool = (CGImageDestinationCopyTypeIdentifiers() as? [String])?.contains("public.heic") ?? false && MTLCreateSystemDefaultDevice()?.supportsFamily(.apple4) == true
    /// 사진 앱에 저장까지 끝난 것들
    var shots: [Taken] { taken.filter { $0.wait != true } }
    /// 찍은 한 장을 뒤에서 처리한다. 카메라는 그동안 계속 쓸 수 있다.
    /// 원본과 기록부터 남기므로, 처리 중에 폰을 잠가도 다음에 열 때 이어서 저장한다
    /// p, ref는 셔터를 누른 순간의 설정이다. 처리되는 사이에 필터를 바꿔도 누를 때 보이던 대로 저장한다
    func finish(_ s: Camera.Shot, ratio: Double, p: Prefs, ref: String?) {
        let l = look(p.look, ref: ref), hold = Hold()
        let t = Taken(id: "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(4))", ratio: ratio, look: p.look, amt: p.amt, ev: l == nil ? 0 : p.ev, tone: s.flashed || l == nil ? nil : s.tone?.turned(s.side), ref: ref, wait: true)
        disk.async {
            let kept = (try? s.data.write(to: t.original)) != nil
            DispatchQueue.main.async {
                guard kept else { return Store.toAlbum(s.data) { ok in self.say(ok ? "폰 용량이 부족해서 필터 없이 저장했어요" : "폰 용량이 부족해서 저장하지 못했어요", 5); hold.end() } }
                self.taken.insert(t, at: 0); self.prune(); self.save(self.taken, "taken"); self.settle(); hold.end()
            }
        }
    }
    private let disk = DispatchQueue(label: "disk", qos: .userInitiated)
    private var running: Set<String> = [], fails: [String: Int] = [:]
    private static let blocked = "사진 앱에 저장하지 못했어요. 설정에서 ‘포즈’의 사진 권한을 켜면 이어서 저장해요."
    private func prune() {
        while taken.count > Store.keep, let i = taken.lastIndex(where: { $0.wait != true }) { let o = taken.remove(at: i); try? FileManager.default.removeItem(at: o.original); try? FileManager.default.removeItem(at: o.thumb) }
    }
    /// 아직 저장되지 않은 사진을 마저 저장한다. 찍은 뒤와 앱을 다시 열 때 부른다
    func settle() {
        // 화면이 꺼졌거나 다른 앱에 가 있으면 그래픽 칩을 쓸 수 없다. 다시 열 때 이어서 한다
        guard !Engine.shared.away, taken.contains(where: { $0.wait == true }) else { return }
        // 권한이 꺼져 있으면 필터부터 입히느라 폰을 달구지 않는다
        if !Store.testing, [.denied, .restricted].contains(PHPhotoLibrary.authorizationStatus(for: .addOnly)) { return say(Store.blocked, 5) }
        for t in taken.reversed() where t.wait == true && !running.contains(t.id) {
            running.insert(t.id); let hold = Hold(), last = (fails[t.id] ?? 0) >= 2, l = look(t.look, ref: t.ref)
            let end = { (saved: Bool) in self.running.remove(t.id); if saved, let i = self.taken.firstIndex(where: { $0.id == t.id }) { self.taken[i].wait = nil; self.save(self.taken, "taken") }; hold.end() }
            line.async {
                guard let d = try? Data(contentsOf: t.original) else { return DispatchQueue.main.async { self.taken.removeAll { $0.id == t.id }; self.save(self.taken, "taken"); end(false) } }
                let r = self.develop(d, ratio: t.ratio, tone: t.tone, look: l, amt: t.amt, ev: t.ev, grain: 0)
                let away = r == nil && Engine.shared.away, out = r ?? (last && !away ? d : nil)
                if let o = out, let b = Engine.open(o, side: 300), let j = Engine.file(b, from: nil, heic: false) { try? j.write(to: t.thumb) }
                DispatchQueue.main.async {
                    if away { end(false); return self.settle() }
                    // 두 번 더 해 본다. 그래도 안 되면 원본이라도 저장한다
                    guard let o = out else { end(false); self.fails[t.id, default: 0] += 1; return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.settle() } }
                    Store.toAlbum(o) { ok in end(ok); if !ok { self.say(Store.blocked, 5) } else if r == nil { self.say("필터를 입히지 못해서 원본으로 저장했어요", 5) } }
                }
            }
        }
    }
    /// 앨범 사진 여러 장에 같은 필터를 입혀 차례로 저장한다. step과 done은 화면 쪽 줄에서 부른다
    func develop(_ list: [(URL, Double)], _ p: Engine.Paint, stop: @escaping () -> Bool, step: @escaping (Int) -> Void, done: @escaping (Int, Int, Bool) -> Void) {
        let hold = Hold(); var ok = 0, bad = 0
        func next(_ i: Int) {
            guard i < list.count, !stop() else { hold.end(); return done(ok, bad, false) }
            // 다른 앱에 가 있으면 그래픽 칩을 쓸 수 없다. 돌아올 때까지 기다린다
            if Engine.shared.away { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { next(i) } }
            line.async {
                let o = autoreleasepool { (try? Data(contentsOf: list[i].0)).flatMap { self.develop($0, ratio: nil, tone: nil, look: p.look, amt: p.amt, ev: list[i].1, grain: p.grain) } }
                DispatchQueue.main.async {
                    guard let o = o else { if Engine.shared.away { return next(i) }; bad += 1; return next(i + 1) }
                    Store.toAlbum(o) { y in
                        if y { ok += 1; step(i); return next(i + 1) }
                        if !Store.testing, [.denied, .restricted].contains(PHPhotoLibrary.authorizationStatus(for: .addOnly)) { hold.end(); return done(ok, list.count - ok, true) }
                        bad += 1; next(i + 1)
                    }
                }
            }
        }
        next(0)
    }
    func mark(_ t: Taken) { if let i = taken.firstIndex(where: { $0.id == t.id }) { taken[i] = t; save(taken, "taken") } }
    /// 가짜 장면으로 시험하는 중인지
    static let testing: Bool = {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        return Mock.on
        #else
        return false
        #endif
    }()
    static func toAlbum(_ d: Data, _ done: @escaping (Bool) -> Void) {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        // 시험할 땐 진짜 사진 앱에 넣지 않고 파일로만 남긴다
        if Mock.on { try? d.write(to: docs.appendingPathComponent("saved.heic")); print("사진 권한 상태", PHPhotoLibrary.authorizationStatus(for: .addOnly).rawValue); return DispatchQueue.main.async { done(true) } }
        #endif
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { s in
            guard s == .authorized || s == .limited else { return DispatchQueue.main.async { done(false) } }
            PHPhotoLibrary.shared().performChanges({ PHAssetCreationRequest.forAsset().addResource(with: .photo, data: d, options: nil) }) { ok, _ in DispatchQueue.main.async { done(ok) } }
        }
    }
}

/// 앱을 나가도 잠깐 더 일할 시간을 받는다. 시간이 다 되면 스스로 끝낸다(안 끝내면 iOS가 앱을 끈다)
final class Hold {
    private var id = UIBackgroundTaskIdentifier.invalid
    init() { id = UIApplication.shared.beginBackgroundTask { self.end() } }
    func end() { if id != .invalid { UIApplication.shared.endBackgroundTask(id); id = .invalid } }
}

/// 작은 사진. 스크롤이 버벅이지 않게 뒤에서 읽는다
struct Thumb: View {
    let url: URL; @State private var im: UIImage?
    private static let cache: NSCache<NSURL, UIImage> = { let c = NSCache<NSURL, UIImage>(); c.countLimit = 150; return c }(), side = min(480, UIScreen.main.scale * 180)
    static func forget(_ u: URL) { cache.removeObject(forKey: u as NSURL) }
    var body: some View {
        Color(white: 0.11).overlay(Group { if let i = im ?? Thumb.cache.object(forKey: url as NSURL) { Image(uiImage: i).resizable().scaledToFill() } }).clipped().contentShape(Rectangle())
            .task(id: url) {
                if let c = Thumb.cache.object(forKey: url as NSURL) { im = c; return }
                let u = url, side = Thumb.side; let r = await Task.detached(priority: .utility) { () -> UIImage? in
                    guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let c = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
                    return UIImage(cgImage: c)
                }.value
                if let r = r { Thumb.cache.setObject(r, forKey: u as NSURL); im = r }
            }
    }
}
