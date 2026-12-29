import SwiftUI
import UIKit

/// 찍은 뒤 보정. 찍은 원본이나 앨범 사진에 필터를 다시 입힌다
struct Edit: View {
    enum Source: Identifiable { case taken(Taken), album([URL]); var id: String { switch self { case .taken(let t): return "t" + t.id; case .album(let u): return "a" + (u.first?.lastPathComponent ?? "") } } }
    /// 앨범에서 고른 사진 한 장. 필터는 다 같이 쓰고 밝기만 사진마다 따로 둔다
    struct Pick: Identifiable, Equatable { let url: URL; var ev = 0.0, done = false; var id: String { url.lastPathComponent } }
    static let most = 30
    let source: Source
    @EnvironmentObject var s: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var m = Darkroom()
    @State private var shot: Taken?; @State private var data: Data?; @State private var look = "재원"; @State private var amt = 1.0; @State private var ev = 0.0; @State private var grain = 0.0; @State private var raw = false; @State private var saving = false; @State private var saved = false; @State private var icons: [String: UIImage] = [:]
    @State private var picks: [Pick] = []; @State private var at = 0; @State private var count = 0; @State private var more = false; @State private var got: [URL] = []
    private var left: [Int] { picks.indices.filter { !picks[$0].done } }

    private var names: [String] { let a = s.names; return shot?.ref != nil && !a.contains("사진처럼") ? a + ["사진처럼"] : a }
    /// 저장할 모습. 원본을 누르고 있어도 바뀌지 않는다
    private var made: Engine.Paint { .init(look: s.look(look, ref: shot?.ref), amt: amt, ev: ev, grain: grain) }
    private var paint: Engine.Paint { raw ? .init(look: nil) : made }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: leave) { Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).frame(width: 48, height: 44) }.accessibilityLabel("뒤로")
                Spacer()
                Text("누르는 동안 원본").font(.system(size: 13, weight: .semibold)).foregroundColor(raw ? gold : .white).padding(.horizontal, 14).frame(height: 34).background(Color(white: 0.14)).clipShape(Capsule())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !raw { raw = true } }.onEnded { _ in raw = false })
                Spacer()
                Button { if picks.count > 1 { saveAll() } else { save() } } label: { Group { if saving { if picks.count > 1 { Text("\(count)/\(left.count + count)").monospacedDigit() } else { ProgressView().tint(.black) } } else { Text(saved ? "저장됨" : left.count > 1 ? "\(left.count)장 저장" : "저장").lineLimit(1).fixedSize() } }.font(.system(size: 15, weight: .bold)).foregroundColor(.black).padding(.horizontal, 12).frame(minWidth: 66).frame(height: 36).background(saved ? Color(white: 0.6) : gold).clipShape(Capsule()) }.disabled(saving || saved || (m.image == nil && picks.count < 2)).padding(.trailing, 10)
            }.frame(height: 48)
            ZStack {
                Zoomer(image: m.image) { step in turn(step) }
                if m.failed { Text("이 사진은 열 수 없어요").foregroundColor(.gray) } else if m.image == nil { ProgressView().tint(.white) }
                VStack { if let t = s.said { Text(t).font(.system(size: 13.5, weight: .medium)).padding(.horizontal, 14).padding(.vertical, 9).background(Color.black.opacity(0.7)).clipShape(RoundedRectangle(cornerRadius: 12)).padding(12) }; Spacer() }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            if shot != nil, s.shots.count > 1 { roll }
            if !picks.isEmpty { tray }
            LookStrip(names: names, now: $look, icons: icons).padding(.top, 10).disabled(saving)
            VStack(spacing: 2) {
                RowBar(title: "세기", value: $amt, range: 0.2...1.5).disabled(look == "없음").opacity(look == "없음" ? 0.35 : 1)
                RowBar(title: "밝기", value: $ev, range: -1...1)
                RowBar(title: "입자", value: $grain, range: 0...1)
            }.padding(.horizontal, 20).padding(.vertical, 8).disabled(saving)
        }
        .foregroundColor(.white).background(Color.black.ignoresSafeArea())
        .onAppear(perform: load)
        .onChange(of: look) { _ in fresh() }.onChange(of: amt) { _ in fresh() }.onChange(of: grain) { _ in fresh() }
        .onChange(of: ev) { v in if picks.indices.contains(at) { if picks[at].ev != v { picks[at].ev = v; picks[at].done = false; draw() } } else { draw() } }
        .sheet(isPresented: $more, onDismiss: { let u = got; got = []; if !u.isEmpty { change(u) } }) { Picker(limit: Edit.most) { u in guard more else { return Ask.toss(u) }; got = u; more = false }.ignoresSafeArea() }
        .onDisappear { m.gone = true; if !saving { Ask.toss(picks.map { $0.url }) } }
        .onChange(of: raw) { _ in m.draw(paint) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in m.draw(paint) }
    }
    /// 최근에 찍은 사진들
    private var roll: some View {
        ScrollViewReader { r in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 4) { ForEach(s.shots) { t in Button { open(t) } label: { Thumb(url: t.thumb).frame(width: 38, height: 38).clipShape(RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(t.id == shot?.id ? Color.white : .clear, lineWidth: 2)) }.id(t.id).accessibilityLabel("찍은 사진") } }.padding(.horizontal, 12)
            }.onChange(of: shot?.id) { i in withAnimation { r.scrollTo(i, anchor: .center) } }
        }.frame(height: 44).padding(.top, 8)
    }

    /// 앨범에서 고른 사진들
    private var tray: some View {
        ScrollViewReader { r in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    Button { more = true } label: { VStack(spacing: 3) { Image(systemName: "photo.on.rectangle").font(.system(size: 14)); Text("다시 고르기").font(.system(size: 9.5, weight: .semibold)).lineLimit(1).fixedSize() }.frame(width: 56, height: 46).background(Color(white: 0.14)).clipShape(RoundedRectangle(cornerRadius: 6)) }
                    ForEach(Array(picks.enumerated()), id: \.element.id) { i, x in
                        Button { show(i) } label: {
                            Thumb(url: x.url).frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(i == at ? gold : .clear, lineWidth: 2.2))
                                .overlay(Group { if x.done { Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundColor(gold).background(Circle().fill(.black)).padding(2) } }, alignment: .bottomTrailing)
                        }.id(x.id).accessibilityLabel("고른 사진 \(i + 1)\(x.done ? ", 저장됨" : "")")
                    }
                }.padding(.horizontal, 12)
            }.onChange(of: at) { i in if picks.indices.contains(i) { withAnimation { r.scrollTo(picks[i].id, anchor: .center) } } }
        }.frame(height: 50).padding(.top, 8).disabled(saving)
    }

    private func draw() { saved = !picks.isEmpty && left.isEmpty; m.draw(paint) }
    /// 다 같이 쓰는 값을 바꾸면 모두 다시 저장할 수 있다
    private func fresh() { for i in picks.indices { picks[i].done = false }; draw() }
    private func leave() { m.gone = true; dismiss() }
    private func change(_ u: [URL]) { let old = picks.map { $0.url }; picks = u.map { Pick(url: $0) }; Ask.toss(old); show(0) }
    private func show(_ i: Int) { guard !saving, picks.indices.contains(i) else { return }; at = i; ev = picks[i].ev; data = try? Data(contentsOf: picks[i].url); begin(nil, nil) }
    private func load() { switch source { case .taken(let t): open(t); case .album(let u): guard picks.isEmpty else { return }; look = s.p.look == "사진처럼" ? "재원" : s.p.look; amt = s.p.amt; picks = u.map { Pick(url: $0) }; show(0) } }
    /// 저장하는 동안엔 다른 사진으로 넘기지 않는다
    private func open(_ t: Taken) { guard !saving else { return }; shot = t; look = t.look; amt = t.amt; ev = t.ev; grain = 0; data = try? Data(contentsOf: t.original); begin(t.ratio, t.tone) }
    private func turn(_ step: Int) { if !picks.isEmpty { return show(at + step) }; guard let t = shot, let i = s.shots.firstIndex(where: { $0.id == t.id }), s.shots.indices.contains(i + step) else { return }; open(s.shots[i + step]) }
    private func begin(_ r: Double?, _ t: Tone?) {
        saved = !picks.isEmpty && left.isEmpty; let list = names.map { ($0, s.look($0, ref: shot?.ref)) }
        m.open(data, r, t, paint) { b, tone in
            var o: [String: UIImage] = [:]; for (n, l) in list { if let q = Engine.shared.render(b, 132, 132, tone, .init(look: l)), let i = Engine.image(q) { o[n] = UIImage(cgImage: i) } }
            DispatchQueue.main.async { icons = o }
        }
    }
    private func save() {
        guard let d = data, !saving else { return }
        saving = true; let hold = Hold(), p = made, r = shot?.ratio, tone = m.tone, s = s, m = m, urls = picks.map { $0.url }; var t = shot; t?.look = look; t?.amt = amt; t?.ev = ev
        s.line.async {
            let o = s.develop(d, ratio: r, tone: tone, look: p.look, amt: p.amt, ev: p.ev, grain: p.grain)
            let end = { (ok: Bool, say: String) in
                hold.end(); if ok, let t = t { s.mark(t) }; s.say(say, ok ? 2.4 : 5)
                // 화면이 이미 닫혔으면 화면 값은 건드리지 않고 받아 둔 파일만 치운다
                if m.gone { return Ask.toss(urls) }
                saving = false; saved = ok; if ok { if let t = t { shot = t }; if picks.indices.contains(at) { picks[at].done = true } }
            }
            guard let o = o else { return DispatchQueue.main.async { end(false, "저장하지 못했어요. 한 번 더 눌러 주세요.") } }
            Store.toAlbum(o) { ok in end(ok, ok ? "사진 앱에 새 사진으로 저장했어요" : "사진 앱에 저장하지 못했어요. 설정에서 ‘포즈’의 사진 권한을 켜 주세요.") }
        }
    }
    /// 고른 사진을 한 장씩 차례로 저장한다. 한 번에 한 장만 열어서 램이 적은 6S에서도 넘치지 않는다
    private func saveAll() {
        guard !saving else { return }
        saving = true; count = 0
        let p = made, todo = left.map { picks[$0] }, urls = picks.map { $0.url }, s = s, m = m
        s.develop(todo.map { ($0.url, $0.ev) }, p, stop: { m.gone }, step: { i in if m.gone { return }; count += 1; if let k = picks.firstIndex(where: { $0.id == todo[i].id }) { picks[k].done = true } }) { ok, bad, denied in
            if m.gone { Ask.toss(urls); return s.say(ok == todo.count ? "\(ok)장을 새 사진으로 저장했어요" : "\(ok)장까지 저장하고 멈췄어요") }
            saving = false; saved = left.isEmpty
            s.say(denied ? "사진 앱에 저장하지 못했어요. 설정에서 ‘포즈’의 사진 권한을 켜 주세요." : bad == 0 ? "\(ok)장을 새 사진으로 저장했어요" : "\(ok)장을 저장했고 \(bad)장은 저장하지 못했어요. 저장을 누르면 남은 사진만 다시 해요.", bad == 0 && !denied ? 2.4 : 5)
        }
    }
}

/// 보정 화면의 미리보기. 막대를 빨리 움직여도 마지막 값만 그린다
final class Darkroom: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var failed = false
    private(set) var tone: Tone?
    private let q = DispatchQueue(label: "darkroom", qos: .userInteractive)
    private var src: CVPixelBuffer?, size = (0, 0), want: Engine.Paint?, running = false, no = 0

    /// 화면이 닫혔는지. 닫힌 뒤에도 저장하는 쪽에서 봐야 해서 화면이 아니라 여기에 둔다
    var gone = false
    func open(_ d: Data?, _ ratio: Double?, _ t: Tone?, _ p: Engine.Paint, then: @escaping (CVPixelBuffer, Tone?) -> Void) {
        no += 1; let n = no; failed = false; src = nil; want = nil
        q.async {
            guard let d = d, let b = Engine.open(d, side: 1700) else { return DispatchQueue.main.async { if n == self.no { self.failed = true; self.image = nil } } }
            let W = CVPixelBufferGetWidth(b), H = CVPixelBufferGetHeight(b), z = ratio.map { Engine.crop(W, H, $0) } ?? (W, H), tone = t ?? Engine.measure(b)
            DispatchQueue.main.async { guard n == self.no else { return }; self.src = b; self.size = z; self.tone = tone; self.draw(self.want ?? p) }
            then(b, tone)
        }
    }
    func draw(_ p: Engine.Paint) {
        want = p; guard !running, let b = src else { return }
        running = true; want = nil; let (w, h) = size, t = tone, n = no
        q.async {
            let im = Engine.shared.render(b, w, h, t, p).flatMap(Engine.image).map { UIImage(cgImage: $0) }
            DispatchQueue.main.async { self.running = false; if n == self.no, let im = im { self.image = im }; if let p = self.want { self.draw(p) } }
        }
    }
}

/// 두 손가락으로 키워 보기, 옆으로 밀어 다음 사진
struct Zoomer: UIViewRepresentable {
    let image: UIImage?, swipe: (Int) -> Void
    final class Box: UIScrollView, UIScrollViewDelegate {
        let pic = UIImageView(); var swipe: ((Int) -> Void)?
        override func layoutSubviews() { super.layoutSubviews(); if zoomScale == 1 { pic.frame = bounds; contentSize = bounds.size } }
        func viewForZooming(in s: UIScrollView) -> UIView? { pic }
        @objc func twice(_ g: UITapGestureRecognizer) { if zoomScale > 1 { setZoomScale(1, animated: true) } else { let p = g.location(in: pic); zoom(to: CGRect(x: p.x - bounds.width / 6, y: p.y - bounds.height / 6, width: bounds.width / 3, height: bounds.height / 3), animated: true) } }
        @objc func side(_ g: UISwipeGestureRecognizer) { if zoomScale == 1 { swipe?(g.direction == .left ? 1 : -1) } }
    }
    func makeUIView(context: Context) -> Box {
        let b = Box(); b.delegate = b; b.maximumZoomScale = 5; b.showsVerticalScrollIndicator = false; b.showsHorizontalScrollIndicator = false; b.pic.contentMode = .scaleAspectFit; b.addSubview(b.pic); b.contentInsetAdjustmentBehavior = .never
        let t = UITapGestureRecognizer(target: b, action: #selector(Box.twice)); t.numberOfTapsRequired = 2; b.addGestureRecognizer(t)
        for d in [UISwipeGestureRecognizer.Direction.left, .right] { let g = UISwipeGestureRecognizer(target: b, action: #selector(Box.side)); g.direction = d; b.addGestureRecognizer(g) }
        return b
    }
    func updateUIView(_ b: Box, context: Context) { b.swipe = swipe; if b.pic.image?.size != image?.size { b.zoomScale = 1; b.setNeedsLayout() }; b.pic.image = image }
}
